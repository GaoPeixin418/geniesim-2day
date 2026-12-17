#!/usr/bin/env bash
# Genie Sim 两天项目 - 云实例分阶段初始化脚本
# 用法: bash init_cloud.sh <stage>
#   stage: check | clone | assets | build | up | smoke | batch | stat | all
#
# 设计原则:
#   1) 每个阶段可单独重跑, 不依赖上一步的完整成功 (checkpoint 式推进)
#   2) 每步日志落盘到 logs/, 失败时保留现场供排查
#   3) 只在 Ubuntu 22.04 + >=24GB NVIDIA GPU + Docker + nvidia-container-toolkit 上运行
#   4) 以 GitHub README / AGENTS.md 为权威; 官网 User Guide 是 3.0 旧文档(Isaac Sim 5.1), 不要照抄

set -uo pipefail

WORKDIR="${GENIESIM_WORKDIR:-$HOME/workspace}"
REPO="$WORKDIR/genie_sim"
LOGDIR="$WORKDIR/geniesim-2day-logs"
mkdir -p "$LOGDIR"

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" | tee -a "$LOGDIR/run.log"; }
die() { log "FAILED: $*"; exit 1; }
stage() {
  log "===== STAGE: $1 ====="
  bash "$0" "$1" >> "$LOGDIR/$1.log" 2>&1 || die "stage $1 失败, 现场日志: $LOGDIR/$1.log"
  log "===== STAGE $1 DONE ====="
}

case "${1:-}" in

check)
  log "OS: $(lsb_release -d 2>/dev/null || cat /etc/os-release | head -2)"
  command -v nvidia-smi >/dev/null || die "找不到 nvidia-smi"
  nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv
  command -v docker >/dev/null || die "未安装 Docker Engine (sudo apt install docker.io / 按官方 apt 源装)"
  docker run --rm --gpus all nvidia/cuda:12.4.1-base-ubuntu22.04 nvidia-smi >/dev/null \
    || die "nvidia-container-toolkit 未生效, 容器内看不到 GPU"
  df -h "$WORKDIR" | tail -1
  log "建议预留 >= 100GB: Isaac Sim 镜像 + 资产库 + checkpoint"
  free -h | head -2
  log "前置检查通过"
  ;;

clone)
  mkdir -p "$WORKDIR"
  cd "$WORKDIR" || die "无法进入 $WORKDIR"
  [ -d "$REPO/.git" ] || git clone https://github.com/AgibotTech/genie_sim.git "$REPO"
  cd "$REPO" || die "clone 后找不到仓库"
  log "HEAD: $(git rev-parse --short HEAD)"
  # CLI 是独立轻量 wheel; geniesim / geniesim_assets 不在 PyPI 上, 不要 pip install geniesim
  python3 -m pip install -e source/geniesim_cli/
  geniesim version
  git submodule update --init -- source/geniesim_ros/src/ros_ws/src/genie_sim_robot_model
  # 开工前先读权威文档, 版本差异极大
  log "请务必阅读: $REPO/AGENTS.md, $REPO/source/AGENTS.md, $REPO/source/README.md#installation-tiers"
  ;;

assets)
  # 国内优先 ModelScope; rolling 分支才是最新资产
  ASSET_DIR="$REPO/source/geniesim/assets"
  if [ ! -d "$ASSET_DIR/.git" ]; then
    git clone https://www.modelscope.cn/datasets/agibot_world/GenieSimAssets.git --branch rolling "$ASSET_DIR"
  else
    git -C "$ASSET_DIR" pull --ff-only
  fi
  du -sh "$ASSET_DIR"
  log "注意: 3.6.0 中 geniesim_assets 是 tier-1 peer, 由 docker entrypoint editable-install;"
  log "      若 README 指定的资产路径不是 source/geniesim/assets, 按 README 设置 GENIESIM_ASSETS_PATH"
  ;;

build)
  cd "$REPO" || die "找不到仓库"
  geniesim docker build 2>&1 | tee -a "$LOGDIR/docker-build.log"
  ;;

up)
  cd "$REPO" || die "找不到仓库"
  geniesim docker up
  geniesim docker into -c 'geniesim status; geniesim doctor' \
    || log "若 into 不支持 -c, 手动: geniesim docker into 然后执行 geniesim status / geniesim doctor / geniesim bootstrap"
  ;;

smoke)
  # 最小闭环: 拿到第一个 result.json 就算阶段成功
  cd "$REPO" || die "找不到仓库"
  ./scripts/download_checkpoint.sh select_color
  bash scripts/server.sh 0 8999 S2R_SELECT_COLOR &
  SERVER_PID=$!
  log "inference server pid=$SERVER_PID, 等待 8999 端口就绪"
  for i in $(seq 1 60); do
    (echo > /dev/tcp/127.0.0.1/8999) >/dev/null 2>&1 && break
    sleep 2
  done
  ./scripts/into.sh -c 'geniesim --config source/geniesim/config/s2r_select_color.yaml --benchmark.preview true' \
    || log "3.6.0 请使用: benchmark run / benchmark list, 以 source/geniesim_benchmark/USAGE.md 为准"
  find "$REPO/output" -name 'result.json' -newer "$LOGDIR/run.log" -print 2>/dev/null \
    || log "未找到新 result.json, 先排查 inference server 日志与容器状态"
  ;;

batch)
  cd "$REPO" || die "找不到仓库"
  ./scripts/into.sh -c './scripts/run_batch_tasks.sh --type if --num-episode 10'
  ./scripts/into.sh -c './scripts/run_batch_tasks.sh --type robust --num-episode 10 --preview'
  log "扰动消融: 对比 if 与 robust 两类套件; 另可用 --benchmark.seed 做多 seed"
  ;;

stat)
  cd "$REPO" || die "找不到仓库"
  ./scripts/into.sh -c 'python3 scripts/stat_average.py output/benchmark'
  log "把 statistics.json / result.json 复制到项目仓库 experiments/ 下留档, 并 git commit"
  ;;

all)
  for s in check clone assets build up smoke batch stat; do stage "$s"; done
  ;;

*)
  echo "用法: bash $0 {check|clone|assets|build|up|smoke|batch|stat|all}"
  echo "日志目录: $LOGDIR"
  echo "降级路径: 若 build/up 卡住超过 4 小时, 放弃仿真闭环,"
  echo "  改为下载 ModelScope agibot_world/GenieSim3.0-Dataset 的 LeRobot v2.1 task suite"
  echo "  做数据分布 / action chunk / 任务指令覆盖面统计分析, 不依赖 GPU 渲染。"
  ;;
esac
