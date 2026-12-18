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
  # 容器已存在（exited）时 CLI 的 up 会直接拒绝，必须 docker start 复用；
  # 就绪判断用「容器 running 状态」而不是 grep 历史日志——
  # 旧日志里的 GENIESIM_READY 会造成假阳性（见 PITFALLS P1-3）。
  if docker ps -a --format '{{.Names}}' | grep -qx geniesim4; then
    echo "[*] 复用已存在的 geniesim4 容器"
    docker start geniesim4
  else
    geniesim docker6.2 up --headless 2>&1 | tee "$LOG/docker_up.log"
  fi
  echo "[*] 等待容器进入 running ..."
  for i in $(seq 1 60); do
    if [ -n "$(docker ps -q --filter name=^geniesim4$ --filter status=running)" ]; then
      echo "[+] geniesim4 running"; return 0
    fi
    sleep 5
  done
  echo "[-] 等待超时，看 docker logs geniesim4"; return 1
}

# 容器内 geniesim 的绝对路径（docker exec 默认 root 登录，PATH 不含此目录）
CCLI=/home/isaac-sim/.local/bin/geniesim

cmd_prep() {
  # 一次性工作区准备（colcon build，可能 10–30 分钟）
  # 架构事实：ros/benchmark 是「容器内命令」——ROS Jazzy 只在容器里有；
  # 容器内 CLI 在 $CCLI（docker exec 默认 root 登录，PATH 不含 ~/.local/bin）。
  # colcon 输出在 install/（ROS 2 约定），不是 devel/（那是 ROS 1 catkin）。
  docker exec geniesim4 bash -lc "
    source /opt/ros/jazzy/setup.bash
    cd /workspace
    $CCLI ros build dev
  " 2>&1 | tee "$LOG/container_prep.log"
}

cmd_fake() {
  # 假推理服务：回显当前关节角，机器人静止，但跑通 websocket/msgpack/评分全链路。
  # 容器是 host 网络模式，容器内监听 0.0.0.0:8999 即宿主 127.0.0.1:8999。
  docker exec -d geniesim4 bash -lc \
    'python3 /workspace/scripts/fake_infer_server.py --listen 0.0.0.0:8999 > /tmp/fake_infer.log 2>&1'
  sleep 3
  docker exec geniesim4 bash -lc "
    $CCLI benchmark check-inference --infer-host=127.0.0.1:8999
  "
}

cmd_run() {
  # 单任务冒烟：1 个 episode，不开录像
  docker exec geniesim4 bash -lc "
    source /opt/ros/jazzy/setup.bash
    source /workspace/devel/setup.bash
    cd /workspace
    $CCLI benchmark run g2op_if_pick_block_color --infer-host=127.0.0.1:8999 \
      --benchmark.num_episode=1 --benchmark.record=false --app.headless=true
  " 2>&1 | tee "$LOG/smoke_run.log"
  echo "[*] 结果文件："
  find /data/genie_sim/output -name "result*.json" -o -name "statistics*.json" 2>/dev/null | head
}

case "${1:-all}" in
  up)   cmd_up ;;
  prep) cmd_prep ;;
  fake) cmd_fake ;;
  run)  cmd_run ;;
  all)  cmd_up && cmd_prep && cmd_fake && cmd_run ;;
  *) echo "usage: $0 [up|prep|fake|run|all]"; exit 1 ;;
esac
