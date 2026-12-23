# 简历段落与面试问答（Genie Sim 评测闭环）

> 所有数字可回溯到 `experiments/` 具体文件，见 `docs/TECHNICAL_REPORT.md` §10。
> 按篇幅给了四种风格，投递时挑一个用；**不要叠加多个版本**。

---

## 版本 A · 一行版（简历空间极紧 / 项目列表）

> **Genie Sim 评测闭环**：24GB 单卡复现智元 Genie Sim 3.6 仿真+评测栈，完成 π0.5 基线
> 100-episode 评测（均分 0.885），用结构化评分树与五维扰动消融定位感知—抓取短板。

## 版本 B · 精简版（2 条 bullet，推荐用于实习投递）

- **环境复现**：在 RTX 4090 24G 上从零构建 Isaac Sim 6.2 + ROS 2 Jazzy 镜像（48.1GB）、
  完成资产与 CLI 配置，打通 WebSocket+msgpack 策略服务与 Benchmark 自动评测全链路。
- **评测与诊断**：对官方 π0.5 基线完成 100-episode 仿真内评测（均分 **0.885**，78/100），
  利用结构化评分树拆解分步得分，定位抓取步瓶颈（Follow 0.99 / PickUp 0.78）与左右臂
  能力不对称（0.81 vs 0.96）；跑通五维扰动消融（各 50 episode），量化出相机位置 −45.8%、
  物体姿态 −40.1%、画质 −30.0%、背景 −2.8%、指令改写 −1.7% 的衰减曲线，
  并用按指令变体打分发现左右臂差距随衰减放大（0.100 → 0.342），指向感知侧数据增强方向。

## 版本 C · 完整版（4 条 bullet，用于项目详述 / 面试自我介绍）

- **背景**：面向智元 Genie Sim Benchmark，在 24GB 云 GPU（RTX 4090，driver 580.119.02）
  上两天内从零复现 v3.6.0 全栈：本地构建 48.1GB Isaac Sim 6.2 镜像、6.5GB/1137 资产选择性下载、
  geniesim CLI + peer 包、colcon 构建、容器化 headless 评测。
- **链路**：搭建「观测 → WebSocket/msgpack → π0.5 policy server（JAX/orbax，6.2GiB checkpoint，
  ~100ms/次，显存 6.8GB）→ 动作 chunk → Isaac Sim 步进 → 结构化评分树」闭环，
  并用 fake policy 完成 20-episode 全链路冒烟验证；自研 `analyze_results.py` 兼容 v3.6
  schema 生成可追溯消融表。
- **结果**：π0.5 基线 100 episode 均分 **0.885**（78 成功 / 22 失败 / 0 invalid），
  分步得分 Follow 0.99 / PickUpOnGripper 0.78；评分树进一步暴露左臂 0.81 vs 右臂 0.96 的
  能力不对称及 `z_diff=0.0000 (need >0.02)` 滑脱型失败模式。
- **消融与归因**：同 checkpoint、同任务、唯一变量为扰动维度的对照协议下完成**五维完整**
  robust 消融（各 50 episode，共 250）：相机位置 0.48（−45.8%）、物体姿态 0.53（−40.1%）、
  画质 0.62（−30.0%）、背景 0.86（−2.8%）、指令改写 0.87（−1.7%）；各维度 PickUp 跌幅
  均远大于 Follow，且左右臂差距随衰减强度放大（0.100 → 0.342），证明扰动优先击穿本来就
  弱的抓取链路而非制造新失败模式，据此反推感知侧数据增强的干预优先级。
- **工程可靠性**：实现 checkpoint-resume 工作流，实例关机中断 48/100 后一键恢复续跑至
  100/100，未重跑既有 episode；沉淀 8 个可复跑脚本与 18 条踩坑记录（含根因与复用规律）。

## 版本 D · 英文版（外企 / 英文简历 / README）

- **Reproduced AgiBot Genie Sim 3.6 (Isaac Sim 6.2 + ROS 2 Jazzy) end-to-end on a single
  24GB RTX 4090**, including a locally built 48.1GB image, selective 6.5GB asset download,
  and a WebSocket/msgpack policy-serving pipeline for the official π0.5 checkpoint.
- **Benchmarked π0.5 on `g2op_if_pick_block_color` (100 episodes, mean score 0.885, 78/100
  success)** and used the structured scoring tree to decompose the aggregate score into
  step-level bottlenecks (Follow 0.99 / PickUpOnGripper 0.78) and a left/right arm asymmetry
  (0.81 vs 0.96) with an identifiable slip failure mode.
- **Ran a complete 5-dimension robustness ablation** (50 episodes each, 250 total, single
  variable = perturbation): camera pose −45.8%, object pose −40.1%, image quality −30.0%,
  background −2.8%, instruction paraphrase −1.7%. Step-level and per-instruction decomposition
  shows perturbations amplify the same grasp-stage weakness and widen the left/right arm gap
  (0.100 → 0.342), motivating perception-side data augmentation over language coverage expansion.
- **Built a checkpoint-resume workflow** that recovered a 48/100 interrupted run to completion;
  shipped 8 reproducible scripts and 18 documented failure cases with root-cause analyses.

---

## 诚实红线（这些不能写）

| ❌ 不能写 | 原因 | ✅ 换成 |
|---|---|---|
| 「实现 sim2real 迁移 / 真机验证」 | 全部结论限于仿真内 | 「Genie Sim Benchmark 仿真内评测」 |
| 「训练出更强模型 / 提升 X%」 | 未做后训练，§6 的增强建议只是假设 | 「反推数据增强的干预优先级」 |
| 「提出新算法 / 新框架」 | 主要贡献是可复现协议与结构性诊断 | 「搭建评测闭环并用评分树定位策略短板」 |
| 「误差棒 / 统计显著」 | 单 seed（`seed=1`），无显著性检验 | 如实写 `seed=1`，注明为初步结果 |
| 「五维在同一次连续运行内完成」 | backgen 是 12-23 补跑，与前四维隔 5 天、不同开机 | 「同协议、不同运行日完成五维」 |
| 「录制视频佐证 0.885 那次评测」 | 录制是独立的 `app.record_video` 短评测（`evaluate_ret_02.json`），与基线评测非同一次运行 | 「录制作为环境真实运行的视觉证据」 |
| 「官方 sim2real 差异 <10% 是本项目的结论」 | 那是平台论文结论 | 引用时标注 arXiv:2601.02078 |

---

## 面试追问与回答要点

**Q：你的创新点是什么？是工程优化还是科研贡献？**
分层答（对应报告 §7）：第一层是工程复现（绕开 CDN 封锁、容器化、19 条踩坑），
对岗位是直接能力证明但非科研贡献；第二层是**可复现评测协议 + 结构性诊断**——
把 0.885 拆成分步瓶颈、左右臂不对称、五维衰减曲线，还发现左右臂差距随衰减单调放大，
这是「评测系统能产生科研洞察」的实证；第三层明确缺口（单 seed、单 checkpoint、无干预闭环），
并说明最有价值的下一步是「诊断 → 增强微调 → 同协议复测」的闭环验证。**不要答「跑分高」**。

**Q：为什么只做评测不做后训练？**
24GB 单卡 + 两天窗口内后训练既不具备统计显著性，也无法验证收益；把算力押在能产出
可信结论、且直接对应 JD「与评测系统定义训练与评测闭环」的一环。

**Q：0.885 是怎么算出来的？和 78/100 有什么区别？**
`average` 是评分树分步得分的加权均值（≈(Follow+PickUp)/2），`completed/attempted` 是
任务成功率，两个不同指标。评分树是 ActionList → ActionSetWaitAny → Follow →
PickUpOnGripper → StepOut，叶节点单独打分再聚合，所以能定位卡在哪一步。

**Q：怎么保证消融的可比性？**
同 checkpoint、同任务、同 CLI 参数（`num_episode=1`、`seed=1`、`headless=true`），
逐项 diff 配置确认 robust 与 if 仅 `task_name` 与 `num_instances` 不同，唯一变量是扰动维度。

**Q：结论能推广到真机吗？**
不能。外部效度限于仿真内 `pick_block_color` 与 G2_omnipicker 本体；单 seed、单 checkpoint、
if 100 ep vs robust 各 50 ep 的样本量差异都在报告 §8 列明。

**Q：踩过最难的坑是什么？**
挑一个能讲机理的（推荐 P0-9 / P1-3 / P1-5 / P1-6）：
- P0-9：BuildKit 存储不在 docker data-root，48GB 镜像构建把根盘写爆 → 迁移 containerd 到 `/data`。
- P1-3：用「grep 历史日志里的 GENIESIM_READY」当就绪信号，旧日志造成假阳性放行 →
  **就绪永远用状态查询，不用日志关键字**。
- P1-5：用「资产清单几乎一样」推断可复用，结果 backgen 缺背景场景 USD 崩溃 →
  文件清单相似度 ≠ 运行时依赖齐全；消融脚本每维度要 fail-fast 前置检查。后来单开资产目录
  下载 837 文件补齐并单跑成功（12-23），是「发现假设错了 → 定位真凶 → 补齐验证」的完整闭环。
- P1-6：按参数名猜语义，`--benchmark.record=true` 以为会录视频，跑完 9 分钟什么都没有 →
  读源码注释发现它是 legacy flag，真开关是 `app.record_video`，产物是 `.webm` 且在
  `output/recording_data`。**配置语义以 dataclass 注释和赋值点为准，探测脚本的搜索根要覆盖平台自己声明的输出路径**。

**Q：如果给你更多算力和时间，下一步做什么？**
优先干预闭环验证（P0 感知侧数据增强 → 同协议复测），其次 3–5 seed 补误差棒，
再扩到多 checkpoint / 多任务族。不是继续堆扰动维度。
