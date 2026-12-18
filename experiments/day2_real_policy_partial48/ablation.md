# Benchmark 消融结果

> 由 `scripts/analyze_results.py` 自动生成；数值来源见 ablation.csv 的 file 列。

## day2_real_policy_partial48

**任务均分（task_average）：0.8646**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 1.0000 | 1 |
| PickUpOnGripper | 0.7292 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Left arm picks up blue block on the table | 0.7000 |
| Left arm picks up yellow block on the table | 0.7500 |
| Left arm picks up green block on the table | 0.7500 |
| Left arm picks up red block on the table | 0.7500 |
| Left arm picks up purple block on the table | 0.7500 |
| Right arm picks up blue block on the table | 0.9000 |
| Right arm picks up red block on the table | 1.0000 |
| Right arm picks up purple block on the table | 1.0000 |
| Right arm picks up green block on the table | 1.0000 |
| Right arm picks up yellow block on the table | 1.0000 |

## Episode 统计

| suite | file | 统计 |
|---|---|---|
| day2_real_policy_partial48 | evaluate_ret_00.json | attempted=48 completed=35 failed=13 |
