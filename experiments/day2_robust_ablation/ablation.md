# Benchmark 消融结果

> 由 `scripts/analyze_results.py` 自动生成；数值来源见 ablation.csv 的 file 列。

## backgen

**任务均分（task_average）：0.8600**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 1.0000 | 1 |
| PickUpOnGripper | 0.7200 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Left arm picks up red block on the table | 0.6666 |
| Left arm picks up yellow block on the table | 0.7000 |
| Right arm picks up blue block on the table | 0.7500 |
| Left arm picks up blue block on the table | 0.7500 |
| Left arm picks up purple block on the table | 0.8334 |
| Right arm picks up green block on the table | 1.0000 |
| Right arm picks up purple block on the table | 1.0000 |
| Right arm picks up yellow block on the table | 1.0000 |
| Left arm picks up green block on the table | 1.0000 |
| Right arm picks up red block on the table | 1.0000 |

## camposgen

**任务均分（task_average）：0.4800**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 0.7400 | 1 |
| PickUpOnGripper | 0.2200 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Left arm picks up red block on the table | 0.1666 |
| Left arm picks up purple block on the table | 0.1666 |
| Left arm picks up green block on the table | 0.2500 |
| Left arm picks up yellow block on the table | 0.5000 |
| Left arm picks up blue block on the table | 0.5000 |
| Right arm picks up yellow block on the table | 0.5000 |
| Right arm picks up blue block on the table | 0.6250 |
| Right arm picks up purple block on the table | 0.6250 |
| Right arm picks up red block on the table | 0.6250 |
| Right arm picks up green block on the table | 0.9166 |

## camqualgen

**任务均分（task_average）：0.6200**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 0.8800 | 1 |
| PickUpOnGripper | 0.3600 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Left arm picks up purple block on the table | 0.4167 |
| Left arm picks up yellow block on the table | 0.5000 |
| Left arm picks up blue block on the table | 0.5833 |
| Right arm picks up blue block on the table | 0.6250 |
| Left arm picks up green block on the table | 0.6250 |
| Right arm picks up red block on the table | 0.6250 |
| Left arm picks up red block on the table | 0.6666 |
| Right arm picks up yellow block on the table | 0.7000 |
| Right arm picks up green block on the table | 0.7500 |
| Right arm picks up purple block on the table | 0.7500 |

## instructgen

**任务均分（task_average）：0.8700**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 0.9800 | 1 |
| PickUpOnGripper | 0.7600 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Have the right gripper lift purple blocks from the tabletop. | 0.0000 |
| Move your left hand to pick red blocks up from the table. | 0.5000 |
| Left arm — reach out and take purple blocks on the table. | 0.5000 |
| Let the left arm retrieve red blocks from the desk. | 0.5000 |
| Left hand: collect red blocks resting on the table. | 0.5000 |
| With the left arm, pick up purple blocks off the table. | 0.5000 |
| Right hand: collect yellow blocks resting on the table. | 0.5000 |
| Have the left gripper lift purple blocks from the tabletop. | 0.5000 |
| Grab purple blocks off the table with your left hand. | 0.5000 |
| Using your left hand, grab blue blocks from the table. | 0.7500 |
| Using your left hand, grab yellow blocks from the table. | 1.0000 |
| With the right arm, pick up blue blocks off the table. | 1.0000 |
| Have the right gripper lift green blocks from the tabletop. | 1.0000 |
| Move your left hand to pick yellow blocks up from the table. | 1.0000 |
| With the right arm, pick up green blocks off the table. | 1.0000 |
| Let the right arm retrieve yellow blocks from the desk. | 1.0000 |
| Move your left hand to pick blue blocks up from the table. | 1.0000 |
| Using your right hand, grab green blocks from the table. | 1.0000 |
| Grab red blocks off the table with your left hand. | 1.0000 |
| Let the right arm retrieve blue blocks from the desk. | 1.0000 |
| Move your left hand to pick green blocks up from the table. | 1.0000 |
| Using your right hand, grab purple blocks from the table. | 1.0000 |
| Have the left gripper lift yellow blocks from the tabletop. | 1.0000 |
| Left arm — reach out and take blue blocks on the table. | 1.0000 |
| Grab red blocks off the table with your right hand. | 1.0000 |
| Right hand: collect green blocks resting on the table. | 1.0000 |
| Let the right arm retrieve purple blocks from the desk. | 1.0000 |
| With the right arm, pick up red blocks off the table. | 1.0000 |
| Grab green blocks off the table with your right hand. | 1.0000 |
| Right hand: collect purple blocks resting on the table. | 1.0000 |
| Let the right arm retrieve red blocks from the desk. | 1.0000 |
| Have the right gripper lift red blocks from the tabletop. | 1.0000 |
| Right arm — reach out and take yellow blocks on the table. | 1.0000 |
| Grab blue blocks off the table with your left hand. | 1.0000 |
| Left hand: collect green blocks resting on the table. | 1.0000 |
| Let the left arm retrieve purple blocks from the desk. | 1.0000 |
| Using your right hand, grab yellow blocks from the table. | 1.0000 |
| Have the left gripper lift red blocks from the tabletop. | 1.0000 |
| Left arm — reach out and take green blocks on the table. | 1.0000 |
| Have the left gripper lift green blocks from the tabletop. | 1.0000 |

## posegen

**任务均分（task_average）：0.5300**（n=1 文件）

### 分步得分（定位策略短板）

| step | mean | n |
|---|---|---|
| Follow | 0.7400 | 1 |
| PickUpOnGripper | 0.3200 | 1 |

### 按指令变体

| instruction | mean score |
|---|---|
| Left arm picks up green block on the table | 0.2500 |
| Left arm picks up purple block on the table | 0.3333 |
| Left arm picks up blue block on the table | 0.3333 |
| Left arm picks up red block on the table | 0.5000 |
| Right arm picks up purple block on the table | 0.5000 |
| Right arm picks up green block on the table | 0.5834 |
| Left arm picks up yellow block on the table | 0.7000 |
| Right arm picks up yellow block on the table | 0.7000 |
| Right arm picks up blue block on the table | 0.7500 |
| Right arm picks up red block on the table | 0.7500 |

## Episode 统计

| suite | file | 统计 |
|---|---|---|
| backgen | evaluate_ret_00.json | attempted=50 completed=36 failed=14 |
| camposgen | evaluate_ret_00.json | attempted=50 completed=11 failed=39 |
| camqualgen | evaluate_ret_00.json | attempted=50 completed=18 failed=32 |
| instructgen | evaluate_ret_00.json | attempted=50 completed=38 failed=12 |
| posegen | evaluate_ret_00.json | attempted=50 completed=16 failed=34 |
