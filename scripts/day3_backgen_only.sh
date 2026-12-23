#!/usr/bin/env bash
# day3_backgen_only.sh — 只补跑 backgen 维度（五维消融最后一维，2026-12-23 补齐）
# 前置：/data/assets_backgen 已下载，background/room 已合并进 /data/assets（= 容器 /geniesim_assets）
# 用法：bash /data/day3_backgen_only.sh   （宿主机 root；需推理服务在线）
set -uo pipefail
LOG=/data/logs; mkdir -p "$LOG"
CCLI=/home/isaac-sim/.local/bin/geniesim
TASK=g2op_robust_backgen_pick_block_color
OUT=/data/genie_sim/output/benchmark/table_task_1_g2_op_backgen/pick_block_color

echo "[0/3] 资产前置检查（P1-5 fail-fast）"
if [ ! -f /data/assets/background/room/room_2/background.usda ]; then
  echo "[-] 缺 background/room/room_2/background.usda，先合并 /data/assets_backgen/background/room"; exit 1
fi
docker exec geniesim4 bash -lc 'ls /geniesim_assets/background/room/room_2/background.usda' || exit 1
echo "[+] 场景 USD 可见"

echo "[1/3] 清 stale lock + 推理服务健康检查"
rm -f "$OUT/.evaluation.lock"
docker exec geniesim4 bash -lc "$CCLI benchmark check-inference --infer-host=127.0.0.1:8999" \
  > "$LOG/backgen_check.log" 2>&1 || { echo "[-] 推理服务不可用"; tail -8 "$LOG/backgen_check.log"; exit 1; }
echo "[+] check-inference PASS"

echo "[2/3] 跑 backgen（50 episode，约 16 分钟）"
su - gpu -c "docker exec geniesim4 bash -lc '
  source /opt/ros/jazzy/setup.bash
  source /workspace/devel/setup.bash
  cd /workspace
  $CCLI benchmark run $TASK --infer-host=127.0.0.1:8999 \
    --benchmark.num_episode=1 --benchmark.record=false --app.headless=true
'" > "$LOG/backgen_run.log" 2>&1
echo "[*] exit=$? | 日志 $LOG/backgen_run.log"
tail -5 "$LOG/backgen_run.log"

echo "[3/3] 统计"
python3 - <<'PY'
import glob, json, os
p='/data/genie_sim/output/benchmark/table_task_1_g2_op_backgen/pick_block_color'
files=sorted(glob.glob(os.path.join(p,'evaluate_ret_*.json')), key=os.path.getmtime)
if not files:
    print('[-] 无结果文件'); raise SystemExit(0)
st=json.load(open(files[-1]))['statistics']
print(os.path.basename(files[-1]), '| run_complete=', st.get('run_complete'),
      '| avg=', st.get('average'), '| counts=', st.get('episode_counts'),
      '| steps=', st.get('weighted_step_scores'))
PY
