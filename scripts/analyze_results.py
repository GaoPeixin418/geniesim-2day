#!/usr/bin/env python3
"""Aggregate Genie Sim Benchmark outputs into an ablation table.

Why this exists: the two-day project needs reproducible numbers, not screenshots.
`run_batch_tasks.sh` writes one result.json per episode and one statistics.json
per task. This script walks those files, extracts the score-like fields, and emits
CSV + Markdown so every number in the resume can be traced back to a file path.

Usage:
    python scripts/analyze_results.py \
        --roots /path/to/output/benchmark/if /path/to/output/benchmark/robust \
        --out experiments/

Design notes:
- Field names differ across Genie Sim 3.x versions. We use a candidate key list
  plus a recursive walk rather than hardcoding one schema. Always inspect the CSV
  and confirm which column is the real success metric before quoting it.
- Standard library only for the core path; matplotlib is optional (chart may be
  absent, table is always produced).
"""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

# Candidate score keys, ordered by confidence. Genie Sim docs mention
# "score aggregation" / "overall average score" but do not publish the schema.
SCORE_KEYS = (
    "score", "success_rate", "success", "avg_score", "average_score",
    "mean_score", "total_score", "reward", "pass_rate",
)
# Keys that are numeric but carry no evaluation meaning -> excluded on purpose,
# otherwise seeds and episode ids get mistaken for scores.
SKIP_KEYS = ("seed", "episode", "episode_id", "index", "step", "num_episode", "id")


def flatten(node, prefix=""):
    """Yield (dotted_key, value) for every scalar in a nested JSON structure."""
    if isinstance(node, dict):
        for key, value in node.items():
            yield from flatten(value, f"{prefix}.{key}" if prefix else str(key))
    elif isinstance(node, list):
        for i, value in enumerate(node):
            yield from flatten(value, f"{prefix}[{i}]")
    elif isinstance(node, (int, float, bool)) and not isinstance(node, bool):
        yield prefix, node


def extract_scores(payload: dict) -> dict:
    """Pick score-like numeric fields from a flattened result payload."""
    found = {}
    for key, value in flatten(payload):
        leaf = key.split(".")[-1].split("[")[0].lower()
        if leaf in SKIP_KEYS:
            continue
        if leaf in SCORE_KEYS or any(k in leaf for k in ("score", "success")):
            found[key] = value
    return found


def collect(root: Path, label: str):
    """Return rows for evaluation outputs under root.

    Supports two schemas:
    - v3.6 real outputs ``evaluate_ret_XX.json``: top-level ``details`` /
      ``statistics`` / ``checkpoint``. statistics.scores maps instruction ->
      list of episode scores; statistics.average is the task mean;
      statistics.weighted_step_scores holds per-step scores (Follow, PickUp...).
    - Legacy ``result.json`` / ``statistics.json`` with flat score-like fields.
    """
    rows = []
    files = (sorted(root.rglob("evaluate_ret_*.json"))
             + sorted(root.rglob("result.json"))
             + sorted(root.rglob("statistics.json")))
    for path in files:
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as exc:
            rows.append({"suite": label, "file": str(path), "status": f"unreadable: {exc}"})
            continue
        try:
            rel = str(path.relative_to(root))
        except ValueError:
            rel = str(path)

        stats = payload.get("statistics") if isinstance(payload, dict) else None
        if isinstance(stats, dict) and "scores" in stats:
            # v3.6 schema: one row per instruction variant + step-level rows.
            scores = stats.get("scores") or {}
            for instr, vals in scores.items():
                vals = [v for v in vals if isinstance(v, (int, float))]
                if not vals:
                    continue
                rows.append({
                    "suite": label, "file": rel,
                    "metric": f"instruction::{instr}",
                    "value": round(sum(vals) / len(vals), 4), "status": "ok",
                })
            for step in stats.get("weighted_step_scores") or []:
                name = step.get("name", "?")
                val = step.get("score")
                if isinstance(val, (int, float)):
                    rows.append({
                        "suite": label, "file": rel,
                        "metric": f"step::{name}",
                        "value": round(float(val), 4), "status": "ok",
                    })
            avg = stats.get("average")
            if isinstance(avg, (int, float)):
                rows.append({
                    "suite": label, "file": rel, "metric": "task_average",
                    "value": round(float(avg), 4), "status": "ok",
                })
            counts = stats.get("episode_counts") or {}
            if counts:
                rows.append({
                    "suite": label, "file": rel, "metric": "episode_counts",
                    "value": "", "status": f"attempted={counts.get('attempted')} "
                                           f"completed={counts.get('completed')} "
                                           f"failed={counts.get('failed')}",
                })
            continue

        # Legacy flat schema fallback.
        scores = extract_scores(payload)
        if not scores:
            rows.append({"suite": label, "file": rel, "status": "no score-like field"})
            continue
        for key, value in scores.items():
            rows.append({
                "suite": label, "file": rel, "metric": key,
                "value": round(float(value), 4), "status": "ok",
            })
    return rows


def write_csv(rows, out: Path):
    fields = ["suite", "file", "metric", "value", "status"]
    target = out / "ablation.csv"
    with target.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fields)
        writer.writeheader()
        for row in rows:
            writer.writerow({k: row.get(k, "") for k in fields})
    return target


def write_markdown(rows, out: Path):
    ok = [r for r in rows if r.get("status") == "ok" and isinstance(r.get("value"), (int, float))]
    info = [r for r in rows if r.get("metric") == "episode_counts"]
    suites = sorted({r["suite"] for r in ok})
    lines = [
        "# Benchmark 消融结果", "",
        "> 由 `scripts/analyze_results.py` 自动生成；数值来源见 ablation.csv 的 file 列。", "",
    ]
    if not ok:
        lines += ["尚无可用数值。先跑评测，再重新生成。", ""]
    else:
        for suite in suites:
            suite_rows = [r for r in ok if r["suite"] == suite]
            lines += [f"## {suite}", ""]
            avg_rows = [r for r in suite_rows if r["metric"] == "task_average"]
            if avg_rows:
                mean = sum(r["value"] for r in avg_rows) / len(avg_rows)
                lines += [f"**任务均分（task_average）：{mean:.4f}**（n={len(avg_rows)} 文件）", ""]
            step_rows = [r for r in suite_rows if r["metric"].startswith("step::")]
            if step_rows:
                lines += ["### 分步得分（定位策略短板）", "", "| step | mean | n |", "|---|---|---|"]
                steps = sorted({r["metric"] for r in step_rows})
                for step in steps:
                    vals = [r["value"] for r in step_rows if r["metric"] == step]
                    lines.append(f"| {step[6:]} | {sum(vals)/len(vals):.4f} | {len(vals)} |")
                lines.append("")
            instr_rows = [r for r in suite_rows if r["metric"].startswith("instruction::")]
            if instr_rows:
                lines += ["### 按指令变体", "", "| instruction | mean score |", "|---|---|"]
                for r in sorted(instr_rows, key=lambda x: x["value"]):
                    lines.append(f"| {r['metric'][13:]} | {r['value']:.4f} |")
                lines.append("")
    if info:
        lines += ["## Episode 统计", "", "| suite | file | 统计 |", "|---|---|---|"]
        for r in info:
            lines.append(f"| {r['suite']} | {r['file']} | {r['status']} |")
        lines.append("")
    bad = [r for r in rows if r.get("status") not in ("ok",) and r.get("metric") != "episode_counts"]
    if bad:
        lines += ["## 未能解析的文件", "", "| suite | file | 原因 |", "|---|---|---|"]
        for r in bad:
            lines.append(f"| {r['suite']} | {r['file']} | {r['status']} |")
        lines.append("")
    target = out / "ablation.md"
    target.write_text("\n".join(lines), encoding="utf-8")
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--roots", nargs="+", required=True,
                        help="benchmark output 目录，可传多个做对比")
    parser.add_argument("--out", default="experiments", help="输出目录")
    args = parser.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    rows = []
    for root_str in args.roots:
        root = Path(root_str)
        if not root.is_dir():
            print(f"[warn] 目录不存在，跳过: {root}")
            continue
        got = collect(root, root.name)
        print(f"[info] {root.name}: {len(got)} rows")
        rows.extend(got)

    csv_path = write_csv(rows, out)
    md_path = write_markdown(rows, out)
    print(f"[done] {csv_path}")
    print(f"[done] {md_path}")
    print("[next] 打开 ablation.csv 确认 metric 列含义，再把结论写进 README / 简历。")


if __name__ == "__main__":
    main()
