# Genie Sim 评测闭环 · 两天冲刺

基于智元 [Genie Sim 3.0](https://github.com/AgibotTech/genie_sim) 开源栈，搭建「Benchmark 自动评测 → 扰动消融 → 后训练接口」的可复现实验链路。

> **当前状态：Day 1（2026-12-17）评测全链路已跑通——假策略冒烟完成 100 episode，评分树、分步得分、episode 统计全部落盘（见 `experiments/day1_smoke_fake_policy/`）。假策略得分 0 是预期（验证管道而非模型能力）；真基线策略评测在 Day 2 进行。**
> 所有量化结果标注真实运行条件，未完成的内容不会写进简历。

## Day 1 实测进度（2026-12-17，闪电算力 RTX 4090/24G Ubuntu 22.04，driver 580.119.02）

| 阶段 | 状态 | 说明 |
|---|---|---|
| 驱动 / Docker / toolkit / buildx | ✅ | driver 580.119.02 满足 Isaac Sim 6.2（≥580）；docker 29.1.3，containerd 共享存储（省一份镜像空间） |
| 主仓 + 子模块 + CLI 3.6.0 | ✅ | `/data/genie_sim` |
| g2op_if 资产 | ✅ | 6.5GB / 1137 文件（选择性下载，非全量），`geniesim_assets` 4.0.0 已装 |
| geniesim4 镜像 | ✅ | 本地构建成功，48.1GB，Python 3.12.3（Docker Hub 被 CDN reset，改走 NGC daocloud 基底 + 阿里云 apt/pip 源，见 PITFALLS P0-6/P0-11） |
| 容器启动 | ✅ | 以非 root `gpu` 用户启动，`GENIESIM_READY` 24 秒（root 起容器会触发 entrypoint remap 冲突，见 P0-12） |
| peer 包 benchmark / ros | ⏳ | 关机前发现缺 `geniesim_benchmark`、`geniesim_ros`，安装被自动关机打断 |
| colcon 构建 / fake server / 冒烟 | ⏳ | Day 2 续跑 |

**Day 2 恢复步骤**（所有状态在 /data 持久盘，开机 10 分钟内续跑）：

```bash
# 1. 开机后（fstab 已配置 /data 自动挂载），启动容器服务
sudo systemctl start containerd docker

# 2. 补齐两个 peer 包（关机前被打断的一步）
python3 -m pip install -e /data/genie_sim/source/geniesim_benchmark
python3 -m pip install -e /data/genie_sim/source/geniesim_ros

# 3. 重启容器（镜像在本地，容器需重建；以 gpu 用户执行）
su - gpu -c 'cd /data/genie_sim && bash /data/day1_smoke.sh up'

# 4. 依次续跑：colcon 构建 → fake 推理服务 → 单任务冒烟
su - gpu -c 'cd /data/genie_sim && bash /data/day1_smoke.sh prep'
su - gpu -c 'cd /data/genie_sim && bash /data/day1_smoke.sh fake'
su - gpu -c 'cd /data/genie_sim && bash /data/day1_smoke.sh run'
```

## 为什么做这个

智元「具身智能算法实习生」JD 明确要求：与数据平台、评测系统一起定义训练与评测闭环，理解 PPO/SAC/DAgger，具备 Isaac 系仿真器经验。Genie Sim 正是智元自家用来训 GO 系列、评测 Genie G2 的仿真与评测基础设施——用它的开源栈做项目，等于提前熟悉目标团队的工具链。

平台把「LLM 生成场景 → 3DGS 重建 → Isaac Sim / ROS 2 仿真 → 数据采集 → Benchmark 五套件评测 + VLM 自动打分 → RLinf 后训练」串成闭环。官方规模：5,140 资产、200+ 任务、100,000+ 场景、10,000+ 小时合成数据，仿真-真机评测差异 < 10%（[arXiv:2601.02078](https://arxiv.org/abs/2601.02078)）。

## 服务器该装什么：CUDA / PyTorch / TensorFlow

**结论：CUDA 必需、PyTorch 主栈、VLA 推理分支额外要 JAX/XLA，TensorFlow 完全不需要。**

| 环节 | 依赖 | 依据 |
|---|---|---|
| 仿真内核 | Isaac Sim 6.2 + ROS 2 Jazzy（容器内自带 Python 3.12） | 平台 README 当前 runtime |
| VLA 推理（π0 / π0.5） | **JAX / Flax + XLA** | `scripts/server.sh` 与 `XLA_PYTHON_CLIENT_MEM_FRACTION=0.3`（JAX 显存预分配变量）；OpenPI 官方实现 |
| 后训练（RLinf） | **PyTorch** | SAC + BC / ResNet-10 CNN encoder，标准 Gym 接口 |
| 数据采集（cuRobo v2）、3DGS 重建 | **PyTorch + CUDA 扩展** | `TORCH_CUDA_ARCH_LIST` 编译参数、gsplat / threedgrut |
| TensorFlow | 不需要 | 全链路无 TF 依赖 |

**最关键的工程判断：不要在宿主机手动装 CUDA toolkit / PyTorch / JAX。** `geniesim docker build` 基于 NVIDIA 官方 Isaac Sim 基础镜像，CUDA、PyTorch、ROS 2 都锁在镜像里，版本已配平。宿主机只需要三样：

1. NVIDIA Driver（Linux 建议最新 Production Branch，≥ 580；Isaac Sim 6.x 官方文档列出 595.58.03）
2. Docker Engine
3. nvidia-container-toolkit

理由：手动装 CUDA 极易与镜像内 CUDA / cuRobo 编译架构 / JAX `cuda12_pip` 版本对不上，是这类部署最常见的时间黑洞。

**硬件门槛**：Ubuntu 22.04/24.04、≥ 24GB 显存（社区实测 4090 24GB 跑通；Isaac Sim 官方最低 RTX 4080 / 16GB）、≥ 50GB SSD（实际建议 100GB+）。**注意**：官方明确 50 系（SM_120）可能无法安装或运行 cuRobo；本机 RTX 5070 Laptop 8GB 不满足完整闭环，故使用云端 24GB 实例。

**版本陷阱**：官网 User Guide（`agibot-world.com/sim-evaluation/docs/#/v3`）仍是 3.0 旧文档（Isaac Sim 5.1、`start_gui.sh`、py3.11）；GitHub README 已到 v3.6.0（Isaac Sim 6.2、Python 3.12、`geniesim docker` CLI）。**以仓库 `AGENTS.md` / `source/README.md` 为准。**

## 快速开始

```bash
# 在云实例上，逐阶段执行；每阶段可单独重跑，日志落在 logs/
bash scripts/init_cloud.sh check     # 驱动 / Docker / GPU 容器内可见性
bash scripts/init_cloud.sh clone     # 仓库 + geniesim CLI wheel + submodule
bash scripts/init_cloud.sh assets    # ModelScope rolling 分支资产
bash scripts/init_cloud.sh build     # 构建 Isaac Sim 6.2 + Jazzy 镜像
bash scripts/init_cloud.sh up        # 启动容器 + status / doctor
bash scripts/init_cloud.sh smoke     # 最小闭环，拿到第一个 result.json
bash scripts/init_cloud.sh batch     # if / robust 套件批量评测
bash scripts/init_cloud.sh stat      # 汇总平均分
```

结果分析（把 `result.json` / `statistics.json` 汇总成消融表）：

```bash
python scripts/analyze_results.py --roots /path/to/output/benchmark/if /path/to/output/benchmark/robust --out experiments/
```

**降级路径**：若镜像构建 / 资产下载卡超过 4 小时，放弃仿真闭环，改为下载 ModelScope `agibot_world/GenieSim3.0-Dataset` 的 LeRobot v2.1 task suite 做数据层分析（数据分布、action chunk、任务指令覆盖面），不依赖 GPU 渲染，保证两天仍有量化产出。

## 目录结构

```
scripts/init_cloud.sh        云实例分阶段初始化
scripts/analyze_results.py   评测结果汇总 / 消融表
experiments/                 量化结果、曲线、消融表（交付物）
docs/PITFALLS.md             踩坑记录模板
```

## 诚实红线

- 没上真机就不写 sim2real 成功；「零样本 Sim2Real、差异 < 10%」是官方论文结论，本项目只能表述为「在 Genie Sim Benchmark 仿真环境内评测」。
- 两天的后训练量不具备统计显著性，只写「接口打通 + 小规模对照」，不编造提升百分比。
- 保留失败的曲线和错误结论的更正记录，按「现象 → 排查顺序 → 真凶 → 可复用规律」写进 `docs/PITFALLS.md`。

## 参考

- 平台仓库：https://github.com/AgibotTech/genie_sim
- 论文：https://arxiv.org/abs/2601.02078
- 榜单：https://robocoliseum.ai/
- 数据集 / 资产：https://modelscope.cn/datasets/agibot_world/GenieSim3.0-Dataset
- 社区实测踩坑：https://github.com/GimpelZhang/genie_sim_v3_tour
