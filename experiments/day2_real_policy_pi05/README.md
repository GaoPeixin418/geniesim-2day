# Day 2 真实基线评测：π0.5（instruction_and_robust_pi05）

**日期**：2026-12-17 23:36–23:49（关机中断，48/100）+ 2026-12-18 10:49–11:18（断点续跑完成，UTC+8）
**环境**：闪电算力 RTX 4090 24G / driver 580.119.02 / Ubuntu 22.04 / geniesim4 镜像（Isaac Sim 6.2 + ROS 2 Jazzy + Python 3.12）
**任务**：`g2op_if_pick_block_color`（`table_task_1_g2_op`，本体 G2_omnipicker）
**策略**：ACoT-VLA 官方基线 π0.5，checkpoint `instruction_and_robust_pi05`（6.2GiB，orbax/JAX），WebSocket+msgpack 推理服务（8999 端口，单次推理 ~100ms，显存 6.8GB）

## 最终结果（run_complete=True，100 episode 完整）

| 指标 | 值 | 解读 |
|---|---|---|
| 任务均分 | **0.885** | 10 指令变体 × 10 episode = 100 episode |
| episode 完成 | 78 / 100 | failed=22，invalid=0 |
| 分步得分 | Follow **0.99** / PickUpOnGripper **0.78** | 瓶颈明确在**抓取步**，不在接近/对准 |
| 单条推理耗时 | ~100 ms | websocket 回包，payload 含图像 ~0.25–2.2MB |
| 总耗时 | 976.8 s（续跑段） | 48 episode 昨晚 + 52 episode 今晨断点续跑 |

## 左右臂不对称（评分树诊断的核心发现）

| 臂 | 均分（n=50） | 明细 |
|---|---|---|
| 右臂 | **0.96** | 红 1.0/0.9、蓝 1.0/0.9、紫 1.0/0.9、绿 1.0/1.0、黄 1.0/0.9 |
| 左臂 | **0.81** | 绿 1.0/1.0、蓝 1.0/0.7、黄 1.0/0.6、红 1.0/0.5、紫 0.9/0.4 |

左臂的失败模式在日志里可直接看到：`PickUpOnGripper Cancelled without success: z_diff=0.0000 (need > 0.02)`——夹爪闭合并把物体推走/滑脱，没抬起来。右臂几乎不犯这个错。这类「策略能力不对称」结论只有结构化评分树 + 分步得分能给出来，是本项目对评测基建价值的核心论证。

## 断点续跑验证（平台能力 + 工程习惯双赢）

- 23:49 实例自动关机切断评测（48/100，均分 0.8646 已落盘，见 `../day2_real_policy_partial48/`）。
- 次日开机后 `scripts/day2_recover.sh` 一键恢复：清 stale `.evaluation.lock` → `docker start` 复用容器 → π0.5 服务（已在跑则跳过）→ check-inference → 同命令重跑，benchmark 按 `checkpoint_manifest.json` 的 planned/finished/remaining 从未完成任务续跑。
- 中断前的 48 episode 结果未被重跑，最终文件 `evaluate_ret_01.json` 是「48 旧 + 52 新」的合并统计。
- 踩坑：恢复首跑因「grep 历史日志里的 GENIESIM_READY 当就绪信号」假阳性失败一次，已修（PITFALLS P1-3）。

## 文件

- `evaluate_ret_01.json`：完整评分树 + statistics（~260KB）
- `checkpoint_manifest.json`：断点清单
- `ablation.csv` / `ablation.md`：`scripts/analyze_results.py` 自动汇总
- 远端日志：`/data/logs/smoke_run_real2.log`（续跑全程）、`/data/logs/infer_agent.log`（推理服务）

## 下一步

- `robust` 套件扰动消融（同一 checkpoint，看扰动下分数衰减）
- 主 README 简历段落更新（只写仿真内评测，不碰 sim2real 红线）
