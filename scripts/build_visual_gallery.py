#!/usr/bin/env python3
"""build_visual_gallery.py — 把云端补拍的真实渲染帧变成本地可展示画廊。

输入：/data/visuals.tar.gz 拉回本地后的解压目录（含 selected/ 与 run.log）
输出：experiments/visuals/selected/*.png + experiments/visuals/gallery.html

设计要点：
- 只搬运「精选帧」（≤12 张）进仓库，原始全帧留在本地归档目录，不推 GitHub。
- 每张图配「同一次运行」的日志文本片段作为证据说明，不生成任何示意图。
- gallery.html 是纯静态单页，无外部依赖，可直接用 present_files 打开。

若宿主没有 ffmpeg、只拿到 .webm，脚本会调用本机 ffmpeg 从视频抽时间线帧
（真实渲染帧，不是生成图），并保留视频原件在 selected/ 供直接播放。

用法：
    python scripts/build_visual_gallery.py --src /path/to/visuals
"""
from __future__ import annotations

import argparse
import html
import shutil
import subprocess
from pathlib import Path

IMG_EXT = (".png", ".jpg", ".jpeg", ".webp", ".gif")
VID_EXT = (".webm", ".mp4", ".avi")


def ffmpeg_exe() -> str | None:
    """系统 ffmpeg 优先，回退到 imageio-ffmpeg 自带的静态二进制。"""
    if shutil.which("ffmpeg"):
        return "ffmpeg"
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except ImportError:
        return None


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--src", required=True, help="解压后的 visuals 目录")
    ap.add_argument("--out", default="experiments/visuals", help="输出目录")
    args = ap.parse_args()

    src = Path(args.src)
    out = Path(args.out)
    (out / "selected").mkdir(parents=True, exist_ok=True)

    frames = sorted(p for p in (src / "selected").glob("*") if p.suffix.lower() in IMG_EXT)
    if not frames:
        print("[warn] selected/ 下没有图片；尝试从 frames/ 等间隔挑 12 张")
        allf = sorted(p for p in (src / "frames").rglob("*") if p.suffix.lower() in IMG_EXT)
        if allf:
            n = min(12, len(allf))
            idx = [round(i * (len(allf) - 1) / (n - 1)) for i in range(n)] if n > 1 else [0]
            frames = [allf[i] for i in idx]

    # 视频按文件名去重（平台会把 concat 结果同时留在 benchmark/ 与 visuals_video/）
    seen = set()
    vids = []
    for p in sorted((src / "videos").rglob("*")):
        if p.suffix.lower() in VID_EXT and p.name not in seen:
            seen.add(p.name)
            vids.append(p)

    # 从每个相机视角抽 4 帧做时间线（真实渲染帧，不是生成图）
    if vids:
        ff = ffmpeg_exe()
        print(f"[=] {len(vids)} 个不同相机视角，ffmpeg={ff}")
        if ff:
            for v in vids:
                out_pat = out / "selected" / f"{v.stem}_%02d.png"
                try:
                    subprocess.run([ff, "-y", "-i", str(v), "-vf",
                                    "fps=1/3,scale=640:-1", str(out_pat)],
                                   check=True, capture_output=True, timeout=180)
                except (FileNotFoundError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
                    print(f"[warn] ffmpeg 抽帧失败 {v.name} ({e})；视频原件仍保留")
        else:
            print("[warn] 无 ffmpeg，跳过抽帧；视频原件仍保留")

    # 视频原件放进输出目录，便于直接播放
    for v in vids:
        dst = out / "selected" / v.name
        if v.resolve() != dst.resolve():
            shutil.copy(v, dst)

    # 统一从 selected/ 收集抽出的帧（含视频名前缀），等间隔精选 ≤12 张
    extracted = sorted(p for p in (out / "selected").glob("*")
                       if p.suffix.lower() in IMG_EXT and p.name.startswith(tuple(v.stem for v in vids)))
    if extracted:
        n = min(12, len(extracted))
        idx = [round(i * (len(extracted) - 1) / (n - 1)) for i in range(n)] if n > 1 else [0]
        frames = [extracted[i] for i in idx]
    elif frames:
        n = min(12, len(frames))
        idx = [round(i * (len(frames) - 1) / (n - 1)) for i in range(n)] if n > 1 else [0]
        frames = [frames[i] for i in idx]

    if not frames and not vids:
        print("[-] 没有任何真实帧或视频，画廊不生成（不用生成图冒充）")
        return

    kept = []
    for i, p in enumerate(frames):
        dst = out / "selected" / f"frame_{i:02d}{p.suffix.lower()}"
        if p.resolve() != dst.resolve():
            shutil.copy(p, dst)
        kept.append(dst)
        print(f"[+] {dst}")

    logtxt = ""
    for name in ("run.log", "check_inference.log"):
        f = src / name
        if f.exists():
            lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
            logtxt += f"===== {name} (tail) =====\n" + "\n".join(lines[-25:]) + "\n\n"
    if logtxt:
        (out / "run_evidence.log").write_text(logtxt, encoding="utf-8")

    cards = "\n".join(
        f'<figure><img src="selected/{p.name}" alt="真实渲染帧 {i+1}">'
        f'<figcaption>帧 {i+1:02d} · {html.escape(p.name)}</figcaption></figure>'
        for i, p in enumerate(kept)
    )
    vid_html = ""
    if vids:
        vid_html = "<h2>真实录制视频（三个相机视角）</h2>" + "\n".join(
            f'<p><video controls style="width:100%;max-width:640px;border-radius:8px">'
            f'<source src="selected/{v.name}" type="video/webm">浏览器不支持内嵌视频，'
            f'请直接打开 selected/{html.escape(v.name)}</video><br>'
            f'<span style="font-size:12px;color:#666">{html.escape(v.name)}</span></p>'
            for v in vids
        )
    page = f"""<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Genie Sim 真实运行画面记录</title>
<style>
body{{font-family:system-ui,-apple-system,"Segoe UI",sans-serif;max-width:1100px;margin:0 auto;padding:2rem 1.5rem;color:#1a1a1a;background:#fff;line-height:1.6}}
h1{{font-size:22px;font-weight:600;margin:0 0 .4rem}}
.sub{{color:#666;font-size:14px;margin:0 0 1.5rem}}
.note{{background:#f6f7f9;border-left:3px solid #378ADD;padding:.8rem 1rem;border-radius:6px;font-size:14px;margin-bottom:1.8rem}}
.grid{{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:16px}}
figure{{margin:0;border:1px solid #e3e3e3;border-radius:10px;overflow:hidden;background:#fafafa}}
img{{width:100%;display:block;aspect-ratio:16/10;object-fit:contain;background:#000}}
figcaption{{font-size:12px;color:#666;padding:.5rem .75rem}}
pre{{background:#f6f7f9;border-radius:8px;padding:1rem;font-size:12px;overflow:auto;white-space:pre-wrap;word-break:break-all}}
h2{{font-size:16px;font-weight:600;margin-top:2.2rem}}
</style></head><body>
<h1>Genie Sim 真实运行画面记录</h1>
<p class="sub">π0.5 策略 · g2op_if_pick_block_color · --benchmark.record=true · headless 渲染帧</p>
<div class="note"><strong>来源说明</strong>：以下全部为 Isaac Sim 在评测过程中实际渲染并落盘的图像帧，
由 <code>scripts/day3_capture_visuals.sh</code> 补拍、<code>scripts/build_visual_gallery.py</code> 等间隔精选。
非示意图、非生成图。同一批运行的日志见 <code>run_evidence.log</code>。</div>
<div class="grid">{cards}</div>
{vid_html}
<h2>同批运行日志（证据）</h2>
<pre>{html.escape(logtxt)}</pre>
</body></html>"""
    (out / "gallery.html").write_text(page, encoding="utf-8")
    print(f"[done] {out / 'gallery.html'} | {len(kept)} 张真实帧")


if __name__ == "__main__":
    main()
