# Genie Sim Benchmark 评测闭环与 π0.5 策略诊断

**技术报告 · 2026-12-17 ~ 2026-12-18（两天冲刺）**

> 一句话结论：在 24GB 云 GPU 上从零复现了智元 Genie Sim 3.6 的仿真 + 评测全链路，
> 对官方 π0.5 基线完成 100-episode 评测（均分 0.885），并用结构化评分树与五维扰动消融，
> 把策略短板定位到「感知—抓取链路」而非语言理解或移动对准。

---

## 0. 摘要（TL;DR）

| 项 | 结果 |
|---|---|
| 环境 | RTX 4090 24G，Ubuntu 22.04，driver 580.119.02，Isaac Sim 6.2 + ROS 2 Jazzy + Python 3.12 |
| 复现规模 | 本地构建 48.1GB 镜像、6.5GB/1137 资产，geniesim 3.6.0 CLI，容器化 headless 评测 |
| 基线 | π0.5（`instruction_and_robust_pi05`），100 episode，均分 **0.885**，78/100 成功 |
| 诊断 | 分步得分 Follow 0.99 / PickUpOnGripper 0.78；左臂 0.81 vs 右臂 0.96 |
| 消融 | **五维全完成**（各 50 ep）；相机位置 −45.8%、物体姿态 −40.1%、画质 −30.0%、背景 −2.8%、指令改写 −1.7% |
| 工程资产 | 8 个可复跑脚本、18 条踩坑记录（P0-1~P0-13、P1-1~P1-5）、结果分析器、断点续跑工作流 |
| 明确未做 | 后训练、sim2real、新算法、多 seed 统计显著性（见 §7 贡献边界） |

**最值得看的三个数字**：0.885（基线）、0.78 与 0.99 的落差（瓶颈定位）、−45.8%（相机位置扰动）。
它们串起来的是一条「评测 → 诊断 → 归因 → 反推干预方向」的完整证据链，而不是单个跑分。

---

## 1. 项目定位与岗位映射

智元「具身智能算法实习生」JD 的核心要求是：与数据平台、评测系统一起定义训练与评测闭环，
理解 PPO/SAC/DAgger，具备 Isaac 系仿真器经验。Genie Sim 是智元自家用于训练 GO 系列、评测
Genie G2 的仿真与评测基础设施，因此用它的开源栈做项目，等价于提前熟悉目标团队的工具链。

平台把「LLM 生成场景 → 3DGS 重建 → Isaac Sim / ROS 2 仿真 → 数据采集 → Benchmark 五套件评测
+ VLM 自动打分 → RLinf 后训练」串成闭环。官方规模：5,140 资产、200+ 任务、100,000+ 场景、
10,000+ 小时合成数据，仿真-真机评测差异 < 10%（arXiv:2601.02078）。

本项目在两天窗口内选择**只做闭环里的「评测 + 诊断」这一环并做扎实**，理由：
后训练在 24GB / 两天内既不具备统计显著性，也无法验证收益；而评测闭环是可完整复现、
可量化、且直接对应 JD 的部分。这不是取舍上的退让，是把有限算力押在能产出可信结论的地方。

---

## 2. 系统栈与环境结论

**结论：CUDA 必需、PyTorch 主栈、VLA 推理分支额外要 JAX/XLA，TensorFlow 完全不需要。**

| 环节 | 依赖 | 依据 |
|---|---|---|
| 仿真内核 | Isaac Sim 6.2 + ROS 2 Jazzy（容器内 Python 3.12.3） | 平台 v3.6.0 runtime |
| VLA 推理（π0 / π0.5） | **JAX / Flax + XLA** | `serve_policy.py`、`XLA_PYTHON_CLIENT_MEM_FRACTION` |
| 后训练（RLinf） | PyTorch | SAC + BC / ResNet-10 encoder |
| 数据采集（cuRobo v2）、3DGS | PyTorch + CUDA 扩展 | `TORCH_CUDA_ARCH_LIST`、gsplat / threedgrut |
| TensorFlow | 不需要 | 全链路无 TF 依赖 |

**最关键的工程判断：不要在宿主机手动装 CUDA toolkit / PyTorch / JAX。**
`geniesim docker build` 基于 NVIDIA 官方 Isaac Sim 基础镜像，CUDA、PyTorch、ROS 2 都锁在镜像里，
版本已配平；手动安装极易与镜像内 CUDA / cuRobo 编译架构 / JAX `cuda12_pip` 版本对不上。
宿主机只需三样：NVIDIA Driver（≥580）、Docker Engine、nvidia-container-toolkit。

实测配置：Docker 29.1.3，containerd 共享存储迁移到 `/data/containerd`（BuildKit 存储不在
docker data-root，不迁移会把根盘写爆，`P0-9`）；镜像 `geniesim4` 本地构建 48.1GB；
容器以非 root `gpu` 用户启动（root 会触发 entrypoint `groupmod` GID 冲突，`P0-12`）；
g2op_if 资产选择性下载 6.5GB / 1137 文件，非全量。

**版本陷阱**：官网 User Guide 仍是 3.0 旧文档（Isaac Sim 5.1 / py3.11 / `start_gui.sh`），
GitHub README 已到 v3.6.0。以仓库 `AGENTS.md` / `source/README.md` 为准。

---

## 3. 评测闭环方法论：为什么评分树是核心

Genie Sim Benchmark 的评分不是「成功 / 失败」二值，而是一棵**结构化评分树**：
ActionList → ActionSetWaitAny → Follow → PickUpOnGripper → StepOut，每个叶节点单独打分，
再按权重聚合成 `statistics.average` 与 `statistics.weighted_step_scores`。

这带来两个普通 rollout 给不了的能力：

1. **分步归因**：`average = 0.885` 本身信息量很低；拆成 Follow 0.99 / PickUp 0.78 后，
   立刻知道瓶颈在抓取而非移动对准。
2. **失败模式可读**：日志直接给出 `PickUpOnGripper Cancelled without success: z_diff=0.0000
   (need > 0.02)`——夹爪闭合并把物体推走/滑脱但没抬起来，而不是笼统的 timeout。

推理链路：Benchmark 通过 WebSocket + msgpack 把观测（含图像，单帧 ~0.25–2.2MB）发给
policy server，server 回 50 步动作 chunk（`left_arm` / `right_arm` 各 50×7 关节角、
`left_effector` / `right_effector` 夹爪量），容器下发到 Isaac Sim 步进。
本项目用官方 π0.5 的 `serve_policy.py`（`--env PI05_GENIE_SIM_INSTRUCTION_AND_ROBUST`，
port 8999），checkpoint 6.2GiB，orbax/JAX restore 32s，模型加载约 4 分钟，
单次推理 ~100ms，显存 6.8GB（`XLA_PYTHON_CLIENT_MEM_FRACTION=0.4`）。

分析侧用自行实现的 `scripts/analyze_results.py`：兼容 v3.6 真实 schema
（`statistics.scores` 按指令变体、`weighted_step_scores` 分步、`average`、`episode_counts`）
与 legacy 平铺 schema，输出 `ablation.csv` / `ablation.md`，保证每个引用数字都能回溯到文件路径。

---

## 4. 实验设计

**可比性论证**：三组实验共享同一 checkpoint、同一任务 `pick_block_color`、同一 CLI 参数
（`--benchmark.num_episode=1`、`--benchmark.record=false`、`--app.headless=true`、
`seed=1`、`model_arc=corobot`）。逐项 diff 配置文件后确认，robust 版与 if 版差异仅在
`task_name` 与 `num_instances`，因此**唯一变量是扰动维度**。

| 组 | 任务 | episode | 目的 |
|---|---|---|---|
| Day1 冒烟 | `g2op_if_pick_block_color` + fake policy | 10 变体 × 2 | 验证链路，不追求分数 |
| Day2 基线 | `g2op_if_pick_block_color` + π0.5 | 10 指令 × 10 = 100 | 拿基线分数 + 评分树诊断 |
| Robust 消融 | 5 个 `g2op_robust_<dim>_pick_block_color` + π0.5 | 每维 5 指令 × 10 = 50 | 量化各扰动维度衰减 |

五个扰动维度：posegen（物体姿态）、camposgen（相机位置）、instructgen（指令改写）、
camqualgen（相机画质）、backgen（背景）。执行顺序按诊断价值排序，保证中途关机时先落盘的是
信息量最大的维度；脚本幂等，中断后重跑自动跳过已完成部分。

**两个不同指标，别混用**：`average` 是分步得分的加权均值（≈ `(Follow + PickUp)/2`），
`completed/attempted` 是任务成功率。下文两者都列。

---

## 5. 结果

### 5.1 Day 1 全链路冒烟（fake policy，2026-12-17 22:24–22:52）

`fake_infer_server.py` 回显当前关节角，机器人原地静止。总分 **0.0 是预期结果**——
作用不是拿分，是验证「场景加载 → 物理步进 → 每步推理调用 → 动作下发 → 评分树落盘」全链路。

| 指标 | 值 |
|---|---|
| 指令变体 / episode | 10 × 2 = 20，`statistics.scores` 每个指令 `[0.0, 0.0]` |
| 评分树 | 完整生成；Follow 失败（没移动）、StepOut 完成（场景初始化成功） |
| 单 episode 墙钟 | ~1.1 min（物理 warmup 后），全程 28.6 min |
| 协议 | websocket + msgpack，单帧 ~262KB，150+ 次推理请求零错误 |
| 冷启动 | 首次物理 0.02 Hz + 120s 初始化超时；缓存复用后 53.88 Hz（P1-1） |

关键收获：确认评分器是**结构化**的，接真策略后这棵树就是诊断短板的核心工具。

### 5.2 Day 2 真实基线（π0.5，100 episode，`run_complete=True`）

| 指标 | 值 | 解读 |
|---|---|---|
| 任务均分 | **0.885** | 10 指令变体 × 10 episode |
| episode | 78 成功 / 22 失败 / 0 invalid | 无脏数据 |
| 分步得分 | Follow **0.99** / PickUpOnGripper **0.78** | 瓶颈在抓取，不在接近/对准 |
| 单条推理 | ~100 ms | websocket 回包 |
| 续跑段耗时 | 976.8 s | 48 episode 昨晚 + 52 episode 今晨 |

**左右臂不对称（评分树诊断的核心发现）**

| 臂 | 均分（n=50） | 明细 |
|---|---|---|
| 右臂 | **0.96** | 红 1.0/0.9、蓝 1.0/0.9、紫 1.0/0.9、绿 1.0/1.0、黄 1.0/0.9 |
| 左臂 | **0.81** | 绿 1.0/1.0、蓝 1.0/0.7、黄 1.0/0.6、红 1.0/0.5、紫 0.9/0.4 |

左臂失败模式在日志里可直接读到：`z_diff=0.0000 (need > 0.02)`，夹爪闭合但没抬起来。
这类「策略能力不对称」结论只有结构化评分树 + 分步得分能给出来。

**断点续跑（平台能力 + 工程习惯双赢）**：23:49 实例自动关机切断评测（48/100，
部分均分 0.8646 已落盘）；次日 `scripts/day2_recover.sh` 一键恢复：清 stale
`.evaluation.lock` → `docker start` 复用容器 → 推理服务 → check-inference → 同命令重跑，
benchmark 按 `checkpoint_manifest.json` 的 planned/finished/remaining 续跑，
48 个旧 episode 未重跑，最终 `evaluate_ret_01.json` 是「48 旧 + 52 新」合并统计。

### 5.3 Robust 五维扰动消融（2026-12-18 四维 1h05m + 12-23 补齐 backgen 626s）

| 扰动维度 | 测什么 | 均分 | Δ vs 0.885 | 成功率 | Δ vs 78% | Follow | PickUp |
|---|---|---|---|---|---|---|---|
| **if 基线** | 无扰动 | **0.885** | — | **78%** | — | 0.99 | 0.78 |
| instructgen | 指令改写 | **0.87** | −1.7% | 76% (38/50) | −2pp | 0.98 | 0.76 |
| backgen | 背景变化 | **0.86** | −2.8% | 72% (36/50) | −6pp | 1.00 | 0.72 |
| camqualgen | 相机画质退化 | **0.62** | −30.0% | 36% (18/50) | −42pp | 0.88 | 0.36 |
| posegen | 物体姿态变化 | **0.53** | −40.1% | 32% (16/50) | −46pp | 0.74 | 0.32 |
| camposgen | 相机位置变化 | **0.48** | **−45.8%** | 22% (11/50) | −56pp | 0.74 | 0.22 |

**五维全部 `run_complete=True`、`invalid=0`**。backgen 于 12-18 首次失败（缺
`/geniesim_assets/background/room/room_2/background.usda`，HDR 贴图在 ≠ 背景场景 USD 在，
P1-4 结论的边界由 P1-5 更正），12-23 单开资产目录下载 837 文件后补齐并单跑（626s，exit=0）。
当初把 backgen 排在最后（预期最弱扰动）的判断被结果证实：只掉 2.8%。

---

## 6. 核心诊断结论：感知—抓取链路是短板

把三组合起来看，证据链是闭合的：

1. **语言与外观泛化稳健，几何/传感器泛化脆弱**。指令改写（−1.7%）与背景变化（−2.8%）
   几乎不掉分，而相机位置（−45.8%）、物体姿态（−40.1%）、画质（−30.0%）三类几何/传感器
   扰动把分数打到基线一半左右。π0.5 对语言措辞和背景纹理不敏感，对相机几何与成像质量极敏感，
   短板在从像素到抓取位姿的空间映射，不在语义理解。
2. **扰动放大的是同一个已知短板，不是制造新失败模式**。每个掉分维度的 PickUp 跌幅都
   显著大于 Follow（Follow−PickUp 差距从基线 0.21 扩大到 0.42–0.52），与基线诊断出的
   抓取瓶颈、左臂滑脱型失败互为印证。
3. **相机位置是最致命的单点**（−45.8%）。强烈提示对固定相机标定的过拟合，训练数据中
   视角分布可能过窄；姿态 −40.1% 次之，对应物体 SE(3) 分布过规整。
4. **扰动优先击穿本来就弱的一侧**（2026-12-23 拉回原始 JSON 后新增的证据）：按
   `statistics.scores` 把每个维度的指令变体拆成左右臂，差距随衰减强度大体单调放大——
   指令改写 0.100、背景 0.160、画质 0.132、姿态 0.233、相机位置 0.342，而基线仅 0.15
   （0.96 vs 0.81）。除画质维略低于背景维外，衰减越重差距越大，即扰动不是均匀拉低
   全部分数，而是**放大既有的能力不对称**。这条只有原始 JSON 的按指令变体打分能给出来，
   是「评分树产生科研洞察」最直接的例证。

**可落地的干预建议（按优先级）**：

| 优先级 | 干预 | 依据 |
|---|---|---|
| P0 | 感知侧数据增强：随机相机位姿 + 物体 SE(3) 扰动 + 图像退化 | 三个掉分维度直接对应这三类增强 |
| P1 | 抓取步专项：针对 `z_diff` 滑脱的夹爪闭合/抬起时序与力控 | 左臂 0.81、基线 PickUp 0.78 |
| P2 | 评测门禁：用 camposgen / posegen 作回归指标而非总分 | 对扰动更敏感，能提前暴露过拟合 |
| 不做 | 扩大语言指令覆盖 | instructgen −1.7%，投入产出比最低 |

需要强调：以上是**由评测数据反推的假设**，本项目没有做后训练去验证它。写进报告是作为
「评测系统如何指导下一步数据/训练」的示范，不是已验证的提升（见 §7、§8）。

---

## 7. 贡献边界：哪些算科研贡献，哪些只算工程

这一节是为了避免把「跑通了」包装成「做出了新东西」。分三层说清楚：

**第一层：工程复现（有价值但不是科研贡献）**
本地构建镜像、绕开 CDN 封锁、资产选择性下载、容器内 CLI 路径、colcon 输出目录、
18 条踩坑记录、断点续跑脚本。这些解决了「在受限网络 + 24GB 单卡 + 两天窗口内把
v3.6 栈跑起来」的真实工程问题，对实习岗位是直接能力证明，但不构成 paper-worthy 贡献。

**第二层：可复现的评测协议与结构性诊断（本项目的主要可陈述贡献）**
- 明确并固化了「同 checkpoint、同任务、唯一变量为扰动维度」的对照协议与可比性论证；
- 用结构化评分树把 `0.885` 这类聚合分数拆解为分步瓶颈与左右臂不对称，并给出可读的失败模式；
- 量化了四个扰动维度的衰减曲线，且证明扰动放大的是同一个已知短板；
- 结果分析器 + 数据溯源，保证每个数字可回溯到具体 JSON。

这一层的价值是**「评测系统能产生科研洞察」的实证**，而不是「提出了新算法」。
在面试里应该这样定位，遇到「你的创新点是什么」时，答的是诊断链条与协议，不是跑分。

**第三层：距离 paper-worthy 还差什么（诚实缺口）**

| 缺口 | 为什么是硬缺口 | 补齐路径 |
|---|---|---|
| 单 seed（`seed=1`） | 无误差棒，衰减差异无统计显著性 | 3–5 seed 重跑，报告均值±标准差 |
| 单 checkpoint、单任务 | 结论只对一个策略一个任务成立 | 加 π0 / 其他 baseline、多任务族 |
| 无干预闭环 | §6 的增强建议是假设，未验证 | 小规模数据增强微调 + 同协议复测，形成「诊断→干预→复测」闭环 |
| 无真机 | 全部结论限于仿真内 | 不做则明确写「仿真内评测」 |
| ~~backgen 未完成~~ | ~~扰动维度缺一维~~ | **已补齐**（2026-12-23，补背景场景 USD 后单跑，见 §5.3） |

**判断**：当前工作是一份扎实的**技术报告 / benchmark 诊断笔记**，够得上面试项目深度与
组会汇报，但不足以独立成文。最有价值的下一步不是再堆维度，而是**做一次干预闭环验证**
（P0 数据增强 → 同协议复测），把「评测系统指导训练」从主张变成结果。

---

## 8. 局限与威胁效度（Threats to Validity）

- **构造效度**：`average` 是分步加权均值，不是任务成功率；两者在报告里分列，引用时须注明。
- **内部效度**：if 基线 100 episode、robust 各 50 episode，样本量不同；单 seed；
  `num_instances=10` 由配置固定，未做样本量敏感性分析。
- **外部效度**：全部结论限于 Genie Sim 仿真内的 `pick_block_color` 与 G2_omnipicker 本体，
  **不涉及 sim2real**。官方「仿真-真机差异 < 10%」是平台论文结论，不能移植为本项目的结论。
- **数据完整性（已闭环）**：前四维数值最初来自云端运行日志；2026-12-23 实例开机后已把
  **五个**原始 `evaluate_ret_00.json`（含补跑的 backgen）拉回
  `experiments/day2_robust_ablation/<dim>/`，用 `analyze_results.py` 复核，
  `average` / `episode_counts` / 分步得分与日志**逐项一致**（见 `ablation.csv` / `ablation.md`）。
  原始 JSON 还额外提供了按指令变体的左右臂拆分，支撑 §6 的第 4 条结论。
- **维度完整性**：backgen 已于 2026-12-23 补齐，五维消融完整；backgen 是独立补跑（相隔 5 天、
  不同实例开机），与 12-18 的四维虽同 checkpoint/同参数/同资产 revision，但严格说不是同一
  连续批次，报告里按「同协议、不同运行日」表述更准确。
- **视觉证据（2026-12-23 已补齐）**：Day1/Day2 全部评测用 `--benchmark.record=false` +
  `--app.headless=true`（省时间与显存的取舍），当时没有真实渲染画面；所有图表都是对评测
  数据的可视化，不是运行截图。**不得用生成图或示意图冒充真实运行记录**。
  2026-12-23 补拍后已拿到真实画面：`experiments/visuals/` 下三段相机录制
  （`head` / `hand_left` / `hand_right`，`.webm`）、12 张时间线抽帧、`gallery.html`，
  以及同批 `run.log` / `check_inference.log` / `evaluate_ret_02.json` 作为证据链。
  补拍关键坑见 PITFALLS **P1-6**（`benchmark.record` 是遗留标志，真开关是 `app.record_video`；
  产物是 `output/recording_data` 下的 `.webm`，不是 `output/benchmark` 下的 png/mp4）。
  录制来自 `app.record_video=true` 的独立短评测，与 §5 的评分结果**不是同一次运行**，
  因此只作为「环境真实跑起来」的视觉证据，不承担分数佐证。

---

## 9. 复现指南

所有状态在 `/data` 持久盘，实例开机后（fstab 已配置自动挂载）：

```bash
# 1. 一键恢复：清 stale lock -> 起/复用容器 -> π0.5 服务 -> check-inference -> 断点续跑
bash /data/day2_recover.sh                     # 仓库副本 scripts/day2_recover.sh

# 2. robust 消融（幂等，自动跳过已完成维度，backgen 缺资产会 fail-fast 提示）
bash /data/day2_robust_ablation.sh            # 仓库副本 scripts/day2_robust_ablation.sh

# 3. 结果分析
python scripts/analyze_results.py --roots experiments/day2_real_policy_pi05 \
                                  --out experiments/day2_real_policy_pi05
```

推理服务参数（复用要点）：
`uv run python scripts/serve_policy.py --env PI05_GENIE_SIM_INSTRUCTION_AND_ROBUST --port 8999`，
`XLA_PYTHON_CLIENT_MEM_FRACTION=0.4`，模型加载 ~4min，显存 6.8GB，单推 ~100ms。

**补拍真实运行画面**（面试展示用，探测式，开机后三步）：

```bash
bash /data/day2_recover.sh             # 1. 起环境（幂等）
bash /data/day3_capture_visuals.sh     # 2. record=true 跑 1 episode，找新增帧并打包 /data/visuals.tar.gz
# 3. 拉回本地并生成画廊：
#    python scripts/remote_exec.py pull /data/visuals.tar.gz experiments/visuals.tar.gz
#    tar -xzf experiments/visuals.tar.gz -C experiments/
python scripts/build_visual_gallery.py --src experiments/visuals
```

`day3_capture_visuals.sh` 不假设产物路径/格式：跑完用 `find` 比对评测前后的媒体文件，
把新增帧等间隔精选 ≤12 张打包，并附同批 `run.log` / `check_inference.log` / 评分 JSON 作为证据。
若 headless 下 `record=true` 不落盘，脚本会打印日志中的 record/render/video 线索与全盘最近媒体文件，
据此改用 Isaac Sim viewport 抓帧。**该流程尚未实测，开机前不声称已拿到画面。**

分阶段初始化脚本 `scripts/init_cloud.sh` 支持 `check / clone / assets / build / up / smoke /
batch / stat`；`scripts/remote_exec.py` 提供 SSH 的 `run / push / pull`，密码经环境变量
`GENIESIM_SSH_PASS` 传入、不落盘。

**降级路径**：若镜像构建 / 资产下载卡超过 4 小时，放弃仿真闭环，改为下载 ModelScope
`agibot_world/GenieSim3.0-Dataset` 的 LeRobot v2.1 task suite 做数据层分析，保证两天仍有量化产出。

---

## 10. 数据来源与文件索引

| 结论 | 可追溯文件 |
|---|---|
| 0.885 / 78 / Follow 0.99 / PickUp 0.78 / 左右臂 | `experiments/day2_real_policy_pi05/evaluate_ret_01.json`、`ablation.md` |
| 部分结果 0.8646 / 断点清单 | `experiments/day2_real_policy_partial48/` |
| 五维衰减、分步分解、左右臂 | `experiments/day2_robust_ablation/<dim>/evaluate_ret_00.json`（5 份）、`ablation.csv` / `ablation.md` |
| Day1 冒烟 | `experiments/day1_smoke_fake_policy/evaluate_ret_00.json`、`ablation.md` |
| 真实运行画面 | `experiments/visuals/gallery.html`（3 相机 webm + 12 抽帧 + 同批日志） |
| 踩坑与更正 | `docs/PITFALLS.md`（P0-1~P0-13、P1-1~P1-6） |
| 环境栈结论 | 仓库 `README.md` §服务器该装什么 |
| 简历段落 | `docs/RESUME_BULLETS.md` |

---

## 11. 后续工作优先级

| 优先级 | 事项 | 前置条件 |
|---|---|---|
| ~~P0~~ | ~~开机拉回四个 JSON 复核~~ | **2026-12-23 已完成（五个全拉回）** |
| ~~P1~~ | ~~补跑 backgen~~ | **2026-12-23 已完成** |
| ~~P1'~~ | ~~补拍真实运行画面~~ | **2026-12-23 已完成，见 `experiments/visuals/`** |
| **P2** | 3–5 seed 重跑关键维度，补误差棒（当前唯一硬缺口之一） | 约 2–3 小时算力 |
| **P3** | 干预闭环：感知侧数据增强微调 + 同协议复测 | 更长算力窗口 + 后训练接口 |
| P4 | 技术报告 → 博客 / 组会 slides | 无 |

**当前判断**：交付层面已无欠账（数据、文档、画面、代码全部可追溯并同步）。
剩余两项都属于「让结论更硬」，不是「补齐交付物」：P2 补统计显著性，P3 把诊断变成可验证的改进。

---

## 参考

- 平台仓库：https://github.com/AgibotTech/genie_sim
- 论文：https://arxiv.org/abs/2601.02078
- 榜单：https://robocoliseum.ai/
- 数据集 / 资产：https://modelscope.cn/datasets/agibot_world/GenieSim3.0-Dataset
- 社区实测踩坑：https://github.com/GimpelZhang/genie_sim_v3_tour
