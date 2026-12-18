#!/usr/bin/env bash
# start_infer_agent.sh — 启动 ACoT-VLA π0.5 本地推理服务（云实例，gpu 用户）
# 用法: bash /data/start_infer_agent.sh [start|stop|status]
# 说明: server.sh 里的 PYTHONPATH 是容器路径（/root/openpi/src），裸机要改；
#       XLA 显存比例 0.4（仿真容器也在用显存，24G 总量得留余量）。
set -uo pipefail
LOG=/data/logs/infer_agent.log
PIDF=/data/logs/infer_agent.pid

start() {
  if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    echo "[=] 已在运行 (pid $(cat $PIDF))"; return 0
  fi
  cd /data/ACoT-VLA
  env \
    CUDA_VISIBLE_DEVICES=0 \
    XLA_PYTHON_CLIENT_MEM_FRACTION=0.4 \
    XLA_PYTHON_CLIENT_PREALLOCATE=false \
    XLA_PYTHON_CLIENT_ALLOCATOR=platform \
    XLA_FLAGS=--xla_gpu_autotune_level=0 \
    PYTHONPATH=/data/ACoT-VLA/src \
    nohup /home/gpu/.local/bin/uv run python scripts/serve_policy.py \
      --env PI05_GENIE_SIM_INSTRUCTION_AND_ROBUST --port 8999 \
      > "$LOG" 2>&1 &
  echo $! > "$PIDF"
  echo "[+] started pid $(cat $PIDF), log: $LOG"
}

stop() {
  [ -f "$PIDF" ] && kill "$(cat "$PIDF")" 2>/dev/null && echo "[-] stopped" || echo "[=] not running"
  rm -f "$PIDF"
}

status() {
  if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    echo "[+] running (pid $(cat $PIDF))"
  else
    echo "[-] not running"
  fi
  tail -5 "$LOG" 2>/dev/null
}

case "${1:-status}" in
  start) start ;; stop) stop ;; status) status ;;
  *) echo "usage: $0 [start|stop|status]"; exit 1 ;;
esac
