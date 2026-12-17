#!/usr/bin/env bash
# day1_smoke.sh — Genie Sim v3.6 Day-1 冒烟序列（在云实例宿主机执行）
# 前提：docker + nvidia-container-toolkit 就绪；/data/genie_sim 已克隆；
#       镜像 registry.agibot.com/genie-sim/geniesim4:latest 已拉取并重打 tag；
#       /data/assets 已有 g2op_if 资产 + 根部 pyproject.toml/README.md；
#       geniesim_cli 与 geniesim_assets 均已 pip install -e。
# 用法：bash day1_smoke.sh [up|prep|fake|run|all]
set -uo pipefail
LOG=/data/logs; mkdir -p "$LOG"

cmd_up() {
  # 起容器（headless）。镜像名/容器名由 CLI 固定：geniesim4
  geniesim docker6.2 up --headless 2>&1 | tee "$LOG/docker_up.log"
  echo "[*] 等待 GENIESIM_READY ..."
  for i in $(seq 1 60); do
    if geniesim docker6.2 logs 2>&1 | grep -q GENIESIM_READY; then
      echo "[+] GENIESIM_READY"; return 0
    fi
    sleep 10
  done
  echo "[-] 等待超时，看 $LOG 与 geniesim docker6.2 logs"; return 1
}

cmd_prep() {
  # 容器内一次性工作区准备（colcon build，可能 10–30 分钟）
  docker exec geniesim4 bash -lc '
    cd /workspace
    export SIM_REPO_ROOT=$PWD
    export SIM_ASSETS=/geniesim_assets
    export GENIESIM_ASSETS_PATH=$SIM_ASSETS
    source /opt/ros/jazzy/setup.bash
    geniesim ros build dev 2>&1 | tail -5
    source devel/setup.bash
    geniesim status
  ' 2>&1 | tee "$LOG/container_prep.log"
}

cmd_fake() {
  # 假推理服务：回显当前关节角，机器人静止，但跑通 websocket/msgpack/评分全链路
  docker exec -d geniesim4 bash -lc \
    'python3 /workspace/scripts/fake_infer_server.py --listen 0.0.0.0:8999 > /tmp/fake_infer.log 2>&1'
  sleep 3
  docker exec geniesim4 bash -lc \
    'geniesim benchmark check-inference --infer-host=127.0.0.1:8999'
}

cmd_run() {
  # 单任务冒烟：1 个 episode，不开录像
  docker exec geniesim4 bash -lc '
    cd /workspace
    source /opt/ros/jazzy/setup.bash; source devel/setup.bash
    geniesim benchmark run g2op_if_pick_block_color --infer-host=127.0.0.1:8999 \
      --benchmark.num_episode=1 --benchmark.record=false --app.headless=true
  ' 2>&1 | tee "$LOG/smoke_run.log"
  echo "[*] 结果文件："; docker exec geniesim4 bash -lc \
    'find /workspace/output -name "result*.json" -o -name "statistics*.json" 2>/dev/null | head'
}

case "${1:-all}" in
  up)   cmd_up ;;
  prep) cmd_prep ;;
  fake) cmd_fake ;;
  run)  cmd_run ;;
  all)  cmd_up && cmd_prep && cmd_fake && cmd_run ;;
  *) echo "usage: $0 [up|prep|fake|run|all]"; exit 1 ;;
esac
