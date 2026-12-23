# 踩坑记录

每条按「现象 → 排查顺序 → 真凶 → 可复用的规律」写，保留失败曲线与错误结论的更正记录。
面试里「你怎么调的」靠的就是这份文件，不要只写「已修复」。

---

## 模板

### 现象
（报错原文 / 曲线异常 / 与预期不符的量化结果，附截图或日志路径）

### 排查顺序
1. （先查什么，为什么先查它）
2. （再查什么）
3. （最后怎么定位）

### 真凶
（根因，能讲清机理，不是「重启就好了」）

### 可复用的规律
（下次遇到同类问题，第一步该做什么）

---

## 已知风险（尚未实测，开工前先读）

| 项 | 现象/来源 | 应对 |
|---|---|---|
| 官方文档滞后 | User Guide 是 3.0（Isaac Sim 5.1 / py3.11），README 是 3.6.0（6.2 / py3.12） | 以 `AGENTS.md` / `source/README.md` 为准，旧教程命令仅作参考 |
| 中国大陆网络 | 22 端口 SSH 常被阻断；GitHub / nvcr.io 拉取慢 | 用 443 端口 `ssh.github.com`；镜像与资产走 ModelScope / 预构建镜像 |
| Headless 渲染 | 无显示器云机上 Isaac Sim 离屏渲染失败 | 挂载宿主 Vulkan 驱动（参考 genie_sim_v3_tour Stage 1 Wiki） |
| cuRobo 编译 | 官方注明 50 系 SM_120 可能无法安装或运行 | 不用 50 系做自动采集；用 3090/4090 |
| 显存争抢 | JAX 默认预分配 75% 显存，与 PyTorch / 仿真容器抢显存 | `XLA_PYTHON_CLIENT_MEM_FRACTION=0.3`、`XLA_PYTHON_CLIENT_PREALLOCATE=false` |

---

## Day 1 实测（2026-12-17，闪电算力 RTX 4090/24G Ubuntu 22.04，driver 580.119.02）

### P0-1 pkill 自刎：复合命令里的 pkill 匹配到自己
- **现象**：SSH 远端执行 `pkill -f 'git submodule'; cd /data/genie_sim && git submodule ...` 整链无任何输出，exit 127。
- **排查顺序**：先怀疑 submodule 又卡 SSH → 分步单跑各段 → 发现连第一个 echo 都没输出 → 意识到 pkill 模式串命中了远端 bash -c 自身的命令行。
- **真凶**：`pkill -f` 的模式是远端整条 shell 命令的子串，pkill 把执行自己的 shell 杀了。
- **可复用规律**：远端复合命令里禁用 `pkill -f <会出现在本命令里的串>`；改用精确进程名或先 `pgrep -af` 确认 PID 再 kill。

### P0-2 git submodule 走 SSH 被墙
- **现象**：`git submodule update --init` 卡在 `The authenticity of host 'github.com'...` 交互提示（pty 等 yes/no），无人值守时永久挂起；配了 known_hosts 后又报 `无法克隆 'git@github.com:...'`。
- **排查顺序**：known_hosts 修复后仍失败 → 但 https clone 主仓库正常 → 判定实例出站 22 端口受限。
- **真凶**：github.com 的 git+ssh（22 端口）不通；https/443 正常。
- **可复用规律**：云实例先 `git config --global url."https://github.com/".insteadOf "git@github.com:"` 再动 submodule；可能交互的 git 操作加 `GIT_SSH_COMMAND='ssh -o StrictHostKeyChecking=no'`。

### P0-3 `pip install -e` 装出 UNKNOWN-0.0.0
- **现象**：`pip3 install -e source/geniesim_cli/` 显示 `Installing collected packages: UNKNOWN` + `Successfully installed UNKNOWN-0.0.0`，`geniesim` 命令不存在。
- **排查顺序**：`pip show` 无元数据 → 查 pyproject.toml 正常 → 怀疑构建链版本 → 升级后重装成功（geniesim_cli-3.6.0）。
- **真凶**：Ubuntu 22.04 自带 pip 22.x + setuptools 59 太老，pyproject 元数据解析失败但 pip 不报错、静默退化成 UNKNOWN。
- **可复用规律**：新机器第一件事 `python3 -m pip install -U pip setuptools wheel`；`Successfully installed UNKNOWN-0.0.0` 就是构建链过老的特征信号。

### P0-4 geniesim_assets 不是主仓库的一部分
- **现象**：`geniesim docker6.2 up` 报 `geniesim_assets is not pip-installed (editable) on the host`；`source/` 下没有 geniesim_assets 目录。
- **排查顺序**：`geniesim status` 提示 run bootstrap → 读 CLI 源码 `_find_assets_src()`：它 import `geniesim_assets` 包并向上找 pyproject.toml 当挂载根 → bootstrap.py 注释写明该包是私有分发，在 ModelScope/HuggingFace 的 **GenieSimAssets 数据集仓库根部**。
- **真凶**：geniesim_assets 的"代码"就是资产仓库本身（repo 根有 pyproject.toml + `__init__.py`），要 `pip install -e <资产下载目录>`。
- **可复用规律**：选择性下载（`geniesim assets download g2op_if`）的索引不含根部 pyproject.toml / README.md，需手动补：`curl -O https://www.modelscope.cn/datasets/agibot_world/GenieSimAssets/resolve/master/pyproject.toml`（+README.md），再 `pip install -e /data/assets`。

### P0-5 v3.6 已没有 download_checkpoint.sh
- **现象**：旧教程的 `./scripts/download_checkpoint.sh select_color` 不存在，`scripts/` 下只有 `fake_infer_server.py`。
- **真凶**：v3.6 把评测流程改为 `geniesim benchmark run <TASK> --infer-host=...`，推理端要自己在 8999 端口起 policy server（websocket + msgpack）；冒烟可用 `scripts/fake_infer_server.py`（回显当前关节角，机器人静止但跑通全链路）。
- **可复用规律**：任何教程里的脚本路径先在仓库 `ls` 验证；命令以 `geniesim --help` 和 `source/geniesim_benchmark/benchmark_test_docs.md` 为准。

### P0-6 镜像加速器只代理 manifest，blob 回源被 GFW reset
- **现象**：`docker pull yonhdee/genie_sim:geniesim4` 配了三个加速器（daocloud/1ms/hub.rat.dev）仍反复 `failed to copy: read tcp ...->104.x/141.x/172.x:443: connection reset by peer`；4 次重试 1.5h，`docker system df` 只有 350MB，几乎没攒下缓存。
- **排查顺序**：tail 拉取日志看失败目标 IP → 104.17.x/141.101.x/172.66.x 全是 Cloudflare（Docker Hub 官方 CDN）→ 说明加速器只回答了 manifest，blob 下载被重定向回源站 → 国内直连 Cloudflare 大文件传输被 reset。
- **真凶**：免费镜像加速器对 docker.io 的代理是「manifest 代理 + blob 回源」，小镜像能过，>10GB 的大 layer 必断；且失败后部分 layer 缓存不保留，重试近乎从头开始。
- **可复用规律**：国内拉大镜像，先看有没有「非 docker.io 的官方源」。本例换道成功：镜像基底是 `nvcr.io/nvidia/isaac-sim:6.2.0.1`（NVIDIA NGC），走 daocloud 的 NGC 代理 `nvcr.m.daocloud.io/nvidia` + 本地构建（`geniesim docker6.2 build --china`，apt/pip 自动切清华源），实测 10.53GB 基底 layer 满速稳定下载，一次不断。

### P0-7 docker.io 包不带 buildx，`docker build` 直接报错
- **现象**：`geniesim docker6.2 build --china` 秒挂：`BuildKit is enabled but the buildx component is missing or broken`。
- **真凶**：Ubuntu 22.04 的 docker.io 29.x 默认启用 BuildKit 但不附带 buildx 插件（docker-ce 才捆绑）。
- **可复用规律**：`apt-get install -y docker-buildx`（0.20.1）即可；或临时 `DOCKER_BUILDKIT=0` 用 legacy builder 兜底。

### P0-8 registry.agibot.com 是内网地址
- **现象**：`docker pull registry.agibot.com/genie-sim/geniesim4:latest` 报 `dial tcp 10.1.64.3:443: i/o timeout`。
- **真凶**：该域名解析到 10.x 私网 IP，是智元内部 registry，公网不可达；README 里的 tag 只是约定名称，不是可用源。
- **可复用规律**：看到 `registry.agibot.com` 的镜像名不要尝试直连，它只是本地 tag 约定；实际获取路径只有 Docker Hub 预构建或本地 build。

### P0-9 BuildKit 的存储不在 docker data-root，构建把根盘写爆
- **现象**：docker daemon 已设 `data-root=/data/docker`，构建仍在 `…/isaac-sim/exts/…/libllvmlite.so: no space left on device` 处失败，路径是 `/var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/...`。
- **排查顺序**：df 发现根盘 15G 空闲而 /data 很空 → 失败路径在 /var/lib/containerd 下 → 确认 buildx 走 buildkit，存储归 containerd 管，与 docker 的 data-root 是两套。
- **真凶**：docker.io 包的 BuildKit 使用系统 containerd 的存储（默认 /var/lib/containerd，在根盘上），Isaac Sim 基底层解开要 21G+，根盘总共只剩 15G。
- **可复用规律**：`containerd config default > /etc/containerd/config.toml` 后把 `root` 改到数据盘并重启 containerd+docker；进一步在 daemon.json 开 `\"features\": {\"containerd-snapshotter\": true}` 让 docker 与 buildkit 共享同一份存储，镜像不存两份（省 25G+）。另外注意 `/etc/containerd` 目录默认不存在，重定向写 config 前要先 mkdir。

### P1-2 modelscope 拉高 typing_extensions，击穿 geniesim_ros 版本约束
- **现象**：`pip install modelscope` 后跑下载脚本报 `modelscope not found`，同时 pip 警告 `geniesim-ros 3.6.0 requires typing_extensions<=4.12.2, but you have 4.16.0`。
- **真凶**：modelscope 依赖链把 typing_extensions 升到 4.16.0，与 geniesim_ros 的 `<=4.12.2` 上限冲突；且 root 装包后 gpu 用户的 PATH 解析顺序问题导致 CLI 不可见。
- **修复**：root 系统级 `pip install modelscope` 后立即 `pip install 'typing_extensions==4.12.2'` 钉回，验证 `import geniesim_ros, geniesim_benchmark` 通过。
- **可复用规律**：**同一宿主 Python 环境混装「仿真栈 + 数据栈」时，每次 pip install 后必须回读一次被升降级的共享包**（pip 输出里的 WARNING 行），特别是 typing_extensions / pydantic / numpy 这类底层包；钉版本比事后排查便宜得多。

### P1-3 grep 历史日志当就绪信号，假阳性放行了后续步骤
- **现象**：实例重启后跑恢复脚本，`geniesim docker6.2 up` 提示 `Container geniesim4 exists (state: exited)` 拒绝启动，但等待循环立刻打印 `[+] GENIESIM_READY` 继续往下走；直到 check-inference 连续 4 分钟失败、`docker ps` 为空才发现**容器根本没起来**。
- **排查顺序**：check-inference 失败 → 先怀疑推理服务（log 显示模型 32s restore 完成、8999 正常监听）→ 排除推理端 → `docker ps` 为空 → 回头读容器启动输出，发现 CLI 拒绝启动的 warning 被忽略。
- **真凶**：`day1_smoke.sh` 的就绪判断是 `geniesim docker6.2 logs | grep GENIESIM_READY`——**容器日志是追加的历史记录**，上次成功运行的 READY 字样还在，grep 必然命中，与本次状态无关。两个独立 bug 叠加：① CLI 的 `up` 只处理「容器不存在」场景，已存在 exited 时拒绝且脚本没处理；② 就绪信号用日志 grep 而非状态查询。
- **修复**：`cmd_up` 改为「容器存在则 `docker start`，不存在才 CLI up」+ 就绪判断改 `docker ps --filter status=running`；π0.5 加载实测 ~4 分钟（6.2GiB checkpoint restore 32s + JAX 编译），check-inference 等待从 4 分钟放宽到 6 分钟。
- **可复用规律**：**「就绪」永远用状态查询（进程/端口/健康检查），不要用日志关键字**——日志是历史不是状态；写自动化脚本时，任何一步的非零退出/警告都要显式分支处理，不能指望后面的步骤兜底。

### P1-4 `geniesim assets download` 需要 --dest，且资产目录按 selector 绑定 release 不可混装
- **现象**：① `geniesim assets download g2op_robust` 直接报 `the following arguments are required: --dest`（昨天能跑是因为当时带了 --dest；且命令 `| tail -3` 把报错刷掉、脚本又没开 `set -e`，失败被静默吞掉）；② 补 `--dest /data/assets` 后报 `Destination belongs to a different release; choose another directory`，exit=1。
- **排查顺序**：读 `download --help` 确认 --dest 语义 → 怀疑目录被 g2op_if 占用 → 读 `/data/assets/.geniesim-assets.json`（release 清单：selectors=["g2op_if"]、revision、每个文件的 sha256）→ 对比 `assets plan g2op_robust` 的输出发现两边是**同一 revision dfa58643、文件数 1137 vs 1138、73 张 HDR 背景两边都有**。
- **真凶**：CLI 把资产目录和「selector 集合的 release」绑定（release_id 由 selectors 算出），防止不同套件混装出版本错乱；而 robust 套件和 if 套件在该 revision 下资产闭包几乎相同，robust 各维度（含 backgen 的 HDR 背景）直接复用现有 /data/assets 即可。
- **修复**：不下载，`day2_robust_ablation.sh` 的 step 0 改为说明性日志。posegen / camposgen / instructgen / camqualgen 四维实跑验证通过。
- **⚠️ 边界更正（见 P1-5）**：当时推断「含 backgen 的 HDR 背景也复用即可」是错的——HDR 贴图确实在，但 backgen 需要的是**背景场景 USD**（`background/room/room_2/background.usda`），不在 if 闭包内。文件清单差 1 个文件，恰好就是它。
- **可复用规律**：遇到「different release」类报错先读目录里的 manifest 文件（`.geniesim-assets.json`），对比 plan 输出的 revision/文件清单再决定动不动；另外 **`cmd | tail -n` 会掩盖退出码**，关键步骤要么 `set -o pipefail`+显式判 rc，要么先落日志再 tail。**「文件清单几乎一样」不等于「运行时依赖齐全」**，差的那 1 个文件可能就是某个维度独占的场景资源。

### P1-5 backgen 崩溃：背景场景 USD 不在资产闭包内（P1-4 结论的边界）
- **现象**：五维消融前四维全部 `run_complete=True`，只有 `g2op_robust_backgen_pick_block_color` 在场景初始化阶段崩溃、无结果文件；日志末尾 `FileNotFoundError: The usd file at path /geniesim_assets/background/room/room_2/background.usda provided wasn't found`。
- **排查顺序**：`tail` 日志定位到 `api_core._add_background_reference → add_reference_to_stage` → 回查 `/data/assets/background/` 只有 `common/ home/ ipc_assets/`，全目录 `find -name 'background.usd*'` 只找到 `home/home_b_aligned/background.usda` → 确认容器挂载 `/data/assets → /geniesim_assets`，路径确实缺 → grep 配置文件发现背景场景路径不在 yaml 里（由任务代码在运行时按 seed 选取），所以配置层面无法预检。
- **真凶**：P1-4 用「文件数 1137 vs 1138、73 张 HDR 两边都有」推断 robust 全维度可复用 if 资产，但 **HDR 贴图 ≠ 背景场景 USD**：backgen 需要 `background/room/room_2/` 这一整套 room 场景（.usda + 依赖），if 基线根本不加载背景场景，自然不在其 release 闭包里。
- **修复/规避（12-18）→ 补齐（12-23）**：先给 `day2_robust_ablation.sh` 加前置文件检查，
  缺文件则明确打印原因并 `continue`，避免白跑 16 分钟后崩溃；当时 backgen 记为未完成、不编造数值。
  12-23 按下方「P1-5 后续」补齐资产后由 `day3_backgen_only.sh` 单跑成功（50 episode，626s，
  avg 0.86 / 36 成功 / Follow 1.0 / PickUp 0.72），**五维消融至此完整**。
- **可复用规律**：消融脚本里**每个维度都要做前置依赖检查**（尤其是只有该维度才加载的资源），失败要 fail-fast 且给出可执行的补齐路径；用「资产清单相似度」做复用判断时必须核对**运行时实际 open 的文件路径**，而不是只看文件数量和类别统计。

### P1-6 `benchmark.record` 是遗留标志，不打开录制（2026-12-23 补拍实测）
- **现象**：为拿真实运行画面，`--benchmark.record=true --app.headless=true` 跑 1 episode（8m57s，exit=0），但 `output/benchmark` 与全盘近期媒体文件均为 0，脚本报「无新增媒体文件」。日志显示 `--app/renderer/resolution/width=1280`、渲染分辨率被压到 320×200、`omni.kit.renderer.capture` 与 `omni.videoencoding` 扩展都启动了，看似具备录制能力却什么都没写。
- **排查顺序**：读 `config/params.py` → 发现 `BenchmarkConfig.record` 注释明确写 `Legacy compatibility flag; recordings no longer contain replay state`，而真正开关是 `AppConfig.record_img` / `AppConfig.record_video` → grep 使用点定位 `api_core.py:167-168`（`self.record_images = config.app.record_img`）与 `task_benchmark.py:557`（`args.record` 只控制 `concat_recordings`）→ 读 `system_utils.recording_output_path()` 得到产物根目录是 `$SIM_REPO_ROOT/output/recording_data`，不是 `output/benchmark` → 读 `local_recorder.py:407` 得到产物格式是 `{cname}.webm`，且最终可经 `--benchmark.record_video_dir` 搬到指定目录。
- **真凶**：**两个独立错误叠加**——① 用错开关：`benchmark.record` 只管收尾 concat，实际写视频由 `app.record_video` / `app.record_img` 控制；② 找错地方和格式：录制产物在 `output/recording_data/<sub_task>/recording_*/video/*.webm`，补拍脚本只在 `output/benchmark` 下找 png/jpg/mp4，即使录到了也发现不了。
- **修复**：补拍命令改为 `--benchmark.record=true --benchmark.record_video_dir=/workspace/output/visuals_video --app.record_video=true`；脚本 `SRC` 改为 `/data/genie_sim/output`（覆盖 recording_data 与 benchmark），`MEDIA` 加 `*.webm`，视频归 `videos/` 并用 ffmpeg 抽时间线帧；`day3_backgen_only.sh` 的资产前置检查保留 P1-5 的 fail-fast。
- **可复用规律**：**配置字段的语义以 dataclass 注释和赋值点为准，不要按名字猜**；「legacy compatibility flag」这类注释是明确的停用信号。其次，探测式脚本的搜索根必须覆盖平台自己声明的输出路径（读 `*_output_path()` 之类的工具函数），产物格式要从写文件的那行代码确认，而不是枚举常见扩展名。

### P1-5 后续（2026-12-23）：backgen 资产补齐路径
- `geniesim assets plan g2op_robust_backgen` 显示 837 文件 / 5.74 GiB unique，确认 P1-4 的「闭包几乎相同」推断对 backgen 不成立。
- 用 `geniesim assets download g2op_robust_backgen --dest /data/assets_backgen` 单开目录（不混装到绑定 g2op_if release 的 `/data/assets`，7m10s，837/837 验证通过），再 `cp -rn /data/assets_backgen/background/room /data/assets/background/` 只补缺失的 room 场景；容器内 `/geniesim_assets/background/room/room_2/background.usda` 已可见。
- **可复用规律**：release 绑定限制的是 CLI 的 download 命令，不限制手工按文件补；「按需补齐单个缺失子树」比整目录替换安全，且不动原 manifest。

### P1-1 首次冒烟：物理初始化 120s 超时（冷启动 warmup 未完成）
- **现象**：`benchmark run` 场景加载成功、`evaluate_ret_00.json` 已生成，但 2 分 40 秒后 `run_on_render_loop timed out after 120s for APICore._collect_init_physics: retired_before_start`，episode 中止、结果文件被清理。
- **排查顺序**：评测日志逐行看时间线 → 发现 `[Physics Callback] 0.02 Hz`（应为 30Hz），1 分钟后才爬到 1.08 Hz → fake server 日志确认**评测期间一次都没被调用**（唯一连接是 check-inference 探活）→ 说明卡在物理 warmup，不是推理协议问题。
- **真凶**：首次运行的冷启动——PhysX 对场景网格做 cooking（日志可见多个 `GPU-compatible convex hull could not be built, fall back to CPU`）、RTX shader 编译，物理步进只有 0.02~1 Hz，120 秒超时太短。cooking/shader 缓存落在持久卷（`geniesim4-isaacsim-kit-cache`、computecache），第二次运行直接复用。
- **修复**：直接重跑（缓存复用）。
- **可复用规律**：Isaac Sim 系首次跑新场景**必然慢一个数量级**，任何超时类报错先看 Physics Callback 频率；超时错误先重试一次再深挖，第二次能过就是 warmup 问题不是配置问题。

### P0-13 ros/benchmark 是容器内命令，且容器内 CLI 不在默认 PATH
- **现象**：宿主跑 `geniesim ros build dev` 报 `ROS is not sourced and no ROS install was found under /opt/ros`；改用 `docker exec geniesim4 bash -lc 'geniesim ...'` 又报 `geniesim: command not found`。
- **排查顺序**：宿主报错说明 CLI 的 ros 子命令是**本地执行**而非转发容器 → 容器内 `which geniesim` 找不到 → `find /home -name geniesim` 定位到 `/home/isaac-sim/.local/bin/geniesim` → `docker inspect` 确认 `/data/genie_sim → /workspace`、`/data/assets → /geniesim_assets` 挂载关系。
- **真凶**：① ros/benchmark 子命令需要 ROS 环境，ROS 只在容器里，所以必须在容器内执行；② 容器内 CLI 装在 isaac-sim 用户的 `~/.local/bin`，而 `docker exec` 默认以 root 登录，PATH 不含该目录；③ colcon（ROS 2）输出目录是 `install/`，之前脚本写的 `devel/setup.bash` 是 ROS 1 catkin 的约定。
- **修复**：`docker exec geniesim4 bash -lc 'source /opt/ros/jazzy/setup.bash; cd /workspace; /home/isaac-sim/.local/bin/geniesim ros build dev'`。
- **可复用规律**：CLI 工具「宿主侧命令」与「容器侧命令」可能同名不同位置，先 `docker inspect` 看挂载、`find` 找可执行文件，再决定在哪一侧执行；写 ROS 2 脚本时 setup 路径一律 `install/setup.bash`。

### P0-12 以 root 跑 CLI，容器 entrypoint groupmod 撞 GID 0 直接退出
- **现象**：`geniesim docker6.2 up --headless` 后等 `GENIESIM_READY` 超时；`docker ps -a` 显示 `Exited (4)`，`docker logs` 停在 `remapping isaac-sim 1234:1234 → 0:0` + `groupmod: GID '0' already exists`。
- **排查顺序**：`docker ps -a`（Exited 而非 Running，等待永远不会成功）→ `docker logs geniesim4`（entrypoint 死在 remap 阶段）→ CLI 源码 `commands/docker.py:637`（`os.getuid()` 直接透传）→ 镜像内 entrypoint.sh（设计意图：把容器内 isaac-sim 用户 remap 成宿主用户，保证 bind-mount 文件属主一致）。
- **真凶**：CLI 把宿主 UID/GID 传给 entrypoint 做用户重映射，root 的 0:0 与容器内已有 root 组冲突；entrypoint 带 `set -e`，groupmod 失败即退出。官方流程假设宿主是非 root 用户。
- **修复**：复用云实例预置的 `gpu` 用户（1000:1000）加 docker 组，`chown -R gpu:gpu` 仓库/资产/日志目录，改用 `su - gpu -c '...'` 跑 CLI。
- **可复用规律**：带「用户 remap」设计的基础设施镜像（NVIDIA Isaac Sim 系列普遍如此）**不要用 root 起容器**；云上自动化习惯性用 root 是最大差异点，起容器前先确认 entrypoint 是否有 remap 逻辑。

### P0-11 清华 tuna 源对云机房 IP 返回 403
- **现象**：`--china` 预设的 `APT_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/ubuntu` 在装第 317 个 deb 时 `403 Forbidden [IP: 101.6.15.130]`，整个 apt 步骤 exit 100。
- **真凶**：tuna 对数据中心 IP 段有反爬/限流策略，云实例拉几百个 deb 易触发；403 不是网络抖动，重试无效。
- **可复用规律**：云机房环境构建优先用商业云镜像站（`mirrors.aliyun.com`），它对机房 IP 友好；tuna/ustc 这类教育网镜像留给校园网/家庭宽带。CLI 预设不合适时，直接手动 `docker build --build-arg APT_MIRROR=... PIP_INDEX_URL=...` 覆盖（CLI 日志里会打印它实际执行的完整命令，照抄改参数即可）。

### P0-10 平台扩容数据盘触发实例重启，且盘不一定自动挂载
- **现象**：控制台扩容数据盘后 SSH 直接断连；重连发现 `up 1 min`（被重启了），`lsblk` 有 150G 的 vdb 但 `df /data` 显示的是根盘 vda3——数据盘没挂上。
- **排查顺序**：uptime 确认重启 → lsblk 确认 vdb 存在且有数据 → 手动 mount 验证内容完好 → resize2fs 扩容文件系统。
- **真凶**：平台扩容 = 更换/扩大底层块设备，需要重启生效；重启后 fstab 里没有 /data 条目（平台镜像不带），盘不会自动挂载。
- **可复用规律**：① 扩容前预期会重启，先把跑着的任务停稳；② 重启后第一件事 `lsblk` + `df` 核对挂载，没挂就 `mount /dev/vdb /data`；③ 立刻写 fstab（用 UUID）；④ `resize2fs` 扩文件系统（本例平台侧已代做）。
