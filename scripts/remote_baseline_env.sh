#!/usr/bin/env bash
# remote_baseline_env.sh — 在云实例安装 uv、初始化子模块、uv sync 装依赖
# 以 gpu 用户执行：su - gpu -c 'bash /data/remote_baseline_env.sh [uv|submodule|sync]'
set -uo pipefail
UV=/home/gpu/.local/bin/uv
export UV_INDEX_URL=https://mirrors.aliyun.com/pypi/simple

cmd_uv() {
  if [ -x "$UV" ]; then echo "[=] uv 已安装: $($UV --version)"; return 0; fi
  curl -LsSf https://astral.sh/uv/install.sh | sh 2>&1 | tail -2
  "$UV" --version
}

cmd_submodule() {
  cd /data/ACoT-VLA
  GIT_LFS_SKIP_SMUDGE=1 git submodule update --init --recursive 2>&1 | tail -3
  git submodule status | head -5
}

cmd_sync() {
  cd /data/ACoT-VLA
  # LFS 跳过（checkpoint 已单独从 ModelScope 下载）
  GIT_LFS_SKIP_SMUDGE=1 "$UV" sync 2>&1 | tail -5
  GIT_LFS_SKIP_SMUDGE=1 "$UV" pip install -e . 2>&1 | tail -2
  "$UV" run python -c "import jax; print('JAX', jax.__version__, jax.devices())"
}

case "${1:-all}" in
  uv) cmd_uv ;;
  submodule) cmd_submodule ;;
  sync) cmd_sync ;;
  all) cmd_uv && cmd_submodule && cmd_sync ;;
  *) echo "usage: $0 [uv|submodule|sync|all]"; exit 1 ;;
esac
