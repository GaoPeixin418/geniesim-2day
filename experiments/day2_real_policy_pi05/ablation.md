# Benchmark 消融结果

> 由 `scripts/analyze_results.py` 自动生成；数值来源见 ablation.csv 的 file 列。

## day2_real_policy_pi05

**任务均分（task_average）：0.8850**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 0.9900 | 1 |
| PickUpOnGripper | 0.7800 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Left arm picks up purple block on the table | 0.6500 |
| Left arm picks up red block on the table | 0.7500 |
| Left arm picks up yellow block on the table | 0.8000 |
| Left arm picks up blue block on the table | 0.8500 |
| Right arm picks up red block on the table | 0.9500 |
| Right arm picks up blue block on the table | 0.9500 |
| Right arm picks up purple block on the table | 0.9500 |
| Right arm picks up yellow block on the table | 0.9500 |
| Left arm picks up green block on the table | 1.0000 |
| Right arm picks up green block on the table | 1.0000 |

## Episode 统计

| suite | file | 统计 |
|---|---|---|
| day2_real_policy_pi05 | evaluate_ret_01.json | attempted=100 completed=78 failed=22 |
