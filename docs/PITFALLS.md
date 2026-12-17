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
