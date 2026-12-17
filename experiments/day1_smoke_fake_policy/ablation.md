# Benchmark 消融结果

> 由 `scripts/analyze_results.py` 自动生成；数值来源见 ablation.csv 的 file 列。

## day1_smoke_fake_policy

**任务均分（task_average）：0.0000**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 0.0000 | 1 |
| PickUpOnGripper | 0.0000 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Right arm picks up red block on the table | 0.0000 |
| Left arm picks up yellow block on the table | 0.0000 |
| Right arm picks up blue block on the table | 0.0000 |
| Left arm picks up green block on the table | 0.0000 |
| Right arm picks up purple block on the table | 0.0000 |
| Left arm picks up red block on the table | 0.0000 |
| Right arm picks up green block on the table | 0.0000 |
| Left arm picks up purple block on the table | 0.0000 |
| Left arm picks up blue block on the table | 0.0000 |
| Right arm picks up yellow block on the table | 0.0000 |

## Episode 统计

| suite | file | 统计 |
|---|---|---|
| day1_smoke_fake_policy | evaluate_ret_00.json | attempted=100 completed=0 failed=100 |
