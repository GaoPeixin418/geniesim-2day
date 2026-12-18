#!/usr/bin/env bash
# day2_baseline_setup.sh — 拉取 Season I 基线推理代码与 checkpoint（在云实例执行）
# 依据：source/geniesim_benchmark/skills/robocoliseum/challenge-baseline-model/SKILL.md
# 用法：bash day2_baseline_setup.sh [clone|ckpt|deps|agent|all]
set -uo pipefail
LOG=/data/logs; mkdir -p "$LOG"
REPO=/data/ACoT-VLA
CKPT_BASE=$REPO/openpi/checkpoints

cmd_clone() {
  # ACoT-VLA 基线推理代码（agibot_world_challenge 分支）
  if [ -d "$REPO/.git" ]; then echo "[=] $REPO 已存在，跳过"; return 0; fi
  git config --global url."https://github.com/".insteadOf "git@github.com:" || true
  cd /data
  git clone --depth 1 -b agibot_world_challenge \
    https://github.com/Anonymous-694/ACoT-VLA.git 2>&1 | tail -3
  ls "$REPO" | head
}

cmd_ckpt() {
  # instruction + robust 两个赛道共用 instruction_and_robust_pi05
  # 下载器：genie_sim 仓 skill 自带（走 ModelScope，无需 rsync/SSH）
  pip install -q modelscope 2>&1 | tail -1 || true
  local DL=/data/genie_sim/source/geniesim_benchmark/skills/robocoliseum/challenge-baseline-model/scripts/download_checkpoint.sh
  mkdir -p "$CKPT_BASE"
  bash "$DL" instruction_and_robust_pi05 "$CKPT_BASE" 2>&1 | tee "$LOG/ckpt_download.log" | tail -5
  du -sh "$CKPT_BASE"/* 2>/dev/null
}

cmd_deps() {
  # 推理代码依赖（JAX/OpenPI 栈；XLA 显存比例在服务启动脚本里控制）
  cd "$REPO"
  if [ -f requirements.txt ]; then
    pip install -q -r requirements.txt 2>&1 | tail -2
  fi
  echo "[*] 依赖安装日志见终端；JAX cuda 插件版本以 requirements 为准"
}

cmd_agent() {
  # 起推理 agent（后台，监听 8999）。启动命令以 ACoT-VLA 仓 README/skill 为准，
  # 这里先探测入口文件，打印出来供确认。
  cd "$REPO"
  echo "[*] 候选入口："
  ls *.py 2>/dev/null | head
  find . -maxdepth 2 -name "*server*.py" -o -maxdepth 2 -name "*agent*.py" -o -maxdepth 2 -name "*infer*.py" 2>/dev/null | grep -v test | head
  echo "[!] 确认入口后用：XLA_PYTHON_CLIENT_MEM_FRACTION=0.3 nohup python3 <入口> --port 8999 > $LOG/infer_agent.log 2>&1 &"
}

case "${1:-all}" in
  clone) cmd_clone ;;
  ckpt)  cmd_ckpt ;;
  deps)  cmd_deps ;;
  agent) cmd_agent ;;
  all)   cmd_clone && cmd_ckpt && cmd_deps && cmd_agent ;;
  *) echo "usage: $0 [clone|ckpt|deps|agent|all]"; exit 1 ;;
esac
