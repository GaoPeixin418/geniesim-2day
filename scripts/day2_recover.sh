#!/usr/bin/env bash
# day2_recover.sh — 实例开机后一键恢复：清 stale lock -> 起容器 -> 起 pi0.5 推理服务 -> 断点续跑真实评测
# 在云实例宿主机以 root 执行：bash /data/day2_recover.sh
# 依据：benchmark 输出目录里的 checkpoint_manifest.json 记录 planned/finished/remaining，
#       重跑同命令会从未完成任务断点续跑；关机残留的 .evaluation.lock 必须先删。
set -uo pipefail
LOG=/data/logs; mkdir -p "$LOG"
CCLI=/home/isaac-sim/.local/bin/geniesim
OUT=/data/genie_sim/output/benchmark/table_task_1_g2_op/pick_block_color

echo "[1/4] 清理关机残留的 evaluation lock"
rm -f "$OUT/.evaluation.lock"

echo "[2/4] 启动 geniesim4 容器（gpu 用户，避免 entrypoint remap 撞 root，见 PITFALLS P0-12）"
su - gpu -c 'cd /data/genie_sim && bash /data/day1_smoke.sh up' || exit 1

echo "[3/4] 启动 pi0.5 推理服务（8999 端口）"
su - gpu -c 'bash /data/start_infer_agent.sh start'
ok=0
# pi0.5 加载实测 ~4 分钟（checkpoint 6.2GiB restore 32s + JAX 编译），等 6 分钟兜底
for i in $(seq 1 36); do
  if docker exec geniesim4 bash -lc "$CCLI benchmark check-inference --infer-host=127.0.0.1:8999" >/dev/null 2>&1; then
    echo "[+] check-inference PASS"; ok=1; break
  fi
  sleep 10
done
[ "$ok" = 1 ] || { echo "[-] 推理服务未就绪，看 /data/logs/infer_agent.log"; exit 1; }

echo "[4/4] 断点续跑真实评测（日志：$LOG/smoke_run_real2.log）"
su - gpu -c "docker exec geniesim4 bash -lc '
  source /opt/ros/jazzy/setup.bash
  source /workspace/devel/setup.bash
  cd /workspace
  $CCLI benchmark run g2op_if_pick_block_color --infer-host=127.0.0.1:8999 \
    --benchmark.num_episode=1 --benchmark.record=false --app.headless=true
'" 2>&1 | tee "$LOG/smoke_run_real2.log"

echo "[*] 完成。统计："
python3 -c "
import json
d=json.load(open('$OUT/evaluate_ret_00.json'))
st=d['statistics']
print('run_complete =', st.get('run_complete'))
print('average =', st.get('average'))
print('episode_counts =', st.get('episode_counts'))
print('weighted_step_scores =', st.get('weighted_step_scores'))
"
