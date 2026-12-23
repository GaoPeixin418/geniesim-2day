# Day 2 · Robust 五维扰动消融（π0.5）

> **数据来源（2026-12-23 已闭环）**：前四维数值最初来自云端运行日志
> `/data/logs/robust_<task>.log` 及 `scripts/day2_robust_ablation.sh` 内嵌的 `statistics` 打印。
> 2026-12-23 实例开机后，**五个**原始 `evaluate_ret_00.json` 全部拉回本地
> `experiments/day2_robust_ablation/<dim>/`（含补跑的 backgen），并用 `scripts/analyze_results.py` 复核：
> `average` / `episode_counts` / 分步得分**与日志逐项一致**（见 `ablation.csv` / `ablation.md`）。
> 原始 JSON 还额外提供按指令变体的左右臂拆分，支撑下方「不对称放大」结论。

## 实验设计

同任务（`pick_block_color`）、同 checkpoint（ACoT-VLA π0.5 `instruction_and_robust_pi05`）、
同 CLI 参数（`num_episode=1`、`num_instances=10`、`seed=1`、`headless=true`）——
**唯一变量是扰动维度**。与 if 基线配置文件逐项比对，差异仅 `task_name` 与 `num_instances`，可比性成立。

- if 基线：100 episode（10 指令 × 10）
- robust 各维度：50 episode（5 指令 × 10），`run_complete=True`

**两个不同指标，别混用**：`average` 是分步得分的加权均值（≈ `(Follow + PickUp)/2`），
`completed/attempted` 是任务成功率。下面两个都列。

## 结果总表

| 扰动维度 | 测什么 | 任务均分 | Δ vs 基线 | 成功率 | Δ vs 基线 | Follow | PickUpOnGripper |
|---|---|---|---|---|---|---|---|
| **if 基线** | 无扰动（固定摆放/视角） | **0.885** | — | **78%** (78/100) | — | 0.99 | 0.78 |
| instructgen | 指令改写 | **0.87** | −0.015 (−1.7%) | **76%** (38/50) | −2pp | 0.98 | 0.76 |
| backgen | 背景变化 | **0.86** | −0.025 (−2.8%) | **72%** (36/50) | −6pp | 1.00 | 0.72 |
| camqualgen | 相机画质退化 | **0.62** | −0.265 (−30.0%) | **36%** (18/50) | −42pp | 0.88 | 0.36 |
| posegen | 物体姿态变化 | **0.53** | −0.355 (−40.1%) | **32%** (16/50) | −46pp | 0.74 | 0.32 |
| camposgen | 相机位置变化 | **0.48** | −0.405 (−45.8%) | **22%** (11/50) | −56pp | 0.74 | 0.22 |

**五维全部 `run_complete=True`、`invalid=0`**，无脏数据。backgen 于 2026-12-23 补齐（补背景场景 USD 后单跑），
当初把它排在最后（预期扰动最弱）的判断被结果证实：只掉 2.8%，是五维里第二温和的。

## 结论（可直接用于报告 / 简历）

1. **语言与外观泛化稳健，几何/传感器泛化脆弱**：指令改写（−1.7%）与背景变化（−2.8%）
   几乎不掉分，而相机位置（−45.8%）、物体姿态（−40.1%）、画质退化（−30.0%）三类
   几何/传感器扰动把分数打到基线一半左右。说明 π0.5 对**语言措辞和背景纹理不敏感，
   但对相机几何与成像质量极敏感**——短板在从像素到抓取位姿的空间映射，不在语义理解。
2. **扰动放大的是同一个已知短板**：基线诊断出瓶颈在 PickUpOnGripper（0.78 vs Follow 0.99）。
   每个掉分维度的 PickUp 跌幅都显著大于 Follow（Follow−PickUp 差距从基线 0.21 扩大到 0.42–0.52），
   与基线的「左臂滑脱型失败（夹爪闭合但未抬起）」互为印证——**扰动不是制造新失败模式，而是放大已有的抓取失败模式**。
3. **相机位置是最致命的单点**（−45.8%）：强烈提示对固定相机标定的过拟合，训练数据中视角分布可能过窄。
4. **可落地的干预建议**：优先做**感知侧数据增强**（随机相机位姿、物体 SE(3) 扰动、图像退化），
   而不是扩大语言指令覆盖面；评测上把 camposgen / posegen 作为回归门禁，比总分更敏感。

这条「基线分数 → 评分树定位短板 → 多维扰动量化衰减 → 反推数据增强方向」的链条，
就是本项目所谓「评测闭环」的完整证据链。

## backgen 补跑记录（曾失败 → 已修复 → 已补齐）

12-18 首次跑 backgen 时崩溃，**没有产出结果文件**，不是跑完得 0 分：

```
FileNotFoundError: The usd file at path
  /geniesim_assets/background/room/room_2/background.usda provided wasn't found
  (api_core._add_background_reference -> add_reference_to_stage)
```

背景场景 USD 不在 g2op_if 的资产闭包内（PITFALLS P1-4 的「robust 复用 if 资产」结论
对前四维成立，对 backgen 不成立，已由 P1-5 更正边界）。

**12-23 补齐路径**：`geniesim assets download g2op_robust_backgen --dest /data/assets_backgen`
单开目录（837/837 文件，5.74 GiB unique，7m10s），再
`cp -rn /data/assets_backgen/background/room /data/assets/background/` 只补缺失的 room 场景，
最后 `scripts/day3_backgen_only.sh` 单跑该维度（50 episode，626s，exit=0）。
结果 `evaluate_ret_00.json`：`run_complete=True`、avg 0.86、36/50 成功、Follow 1.0 / PickUp 0.72。

## 不对称放大（原始 JSON 复核后新增）

把每个维度的 `statistics.scores` 按指令变体拆成左右臂，差距随衰减强度大体单调放大：

| 维度（按均分降序） | 左臂 | 右臂 | 差距 | 该维均分 |
|---|---|---|---|---|
| instructgen | 0.821 | 0.921 | 0.100 | 0.87 |
| backgen | 0.790 | 0.950 | 0.160 | 0.86 |
| camqualgen | 0.558 | 0.690 | 0.132 | 0.62 |
| posegen | 0.423 | 0.657 | 0.233 | 0.53 |
| camposgen | 0.317 | 0.658 | **0.342** | 0.48 |

基线差距仅 0.15（0.96 vs 0.81）。除画质维略低于 backgen 外，衰减越重的维度左右臂差距越大，
说明扰动**不是均匀拉低全部分数，而是优先击穿本来就弱的左臂**，与「放大同一抓取短板」一致。
数据来自 `ablation.md` 的按指令变体表。

## 待回填项

- [x] 开机后 pull 五个 `evaluate_ret_00.json`（2026-12-23 完成，落在 `<dim>/` 子目录）
- [x] 运行 `analyze_results.py` 复核并生成 `ablation.csv` / `ablation.md`（逐项一致）
- [x] 补跑 backgen（背景场景 USD 已补齐，2026-12-23 完成）
- [x] 汇总进最终技术报告
- [x] 补拍真实运行画面（`experiments/visuals/`，2026-12-23 完成）
