#!/usr/bin/env bash
# day2_robust_ablation.sh — robust 套件五维度消融（同一 pi0.5 checkpoint，与 if 基线同参数保证可比）
# 维度顺序按诊断价值：posegen 物体姿态 > camposgen 相机位置 > instructgen 指令改写 > camqualgen 相机画质 > backgen 背景
# 用法：bash /data/day2_robust_ablation.sh   （宿主机 root 执行；幂等，中断后重跑会断点续跑）
set -uo pipefail
LOG=/data/logs; mkdir -p "$LOG"
CCLI=/home/isaac-sim/.local/bin/geniesim
TASKS="g2op_robust_posegen_pick_block_color g2op_robust_camposgen_pick_block_color g2op_robust_instructgen_pick_block_color g2op_robust_camqualgen_pick_block_color g2op_robust_backgen_pick_block_color"

echo "[0/3] 资产检查"
# 实测结论（PITFALLS P1-4）：g2op_if 与 g2op_robust 是同一 revision 下近乎相同的资产闭包
#（1137 vs 1138 文件，73 张 HDR 背景两者都有），资产的 release 清单按 selector 绑定目录、
# 不支持混装（"Destination belongs to a different release"）——所以 robust 直接复用 /data/assets，无需重下。
echo "[=] robust 复用 g2op_if 资产（同 revision dfa58643，含 73 张 HDR 背景）"

echo "[1/3] 推理服务健康检查"
docker exec geniesim4 bash -lc "$CCLI benchmark check-inference --infer-host=127.0.0.1:8999" || {
  echo "[-] 推理服务不可用，先 bash /data/start_infer_agent.sh start"; exit 1; }

echo "[2/3] 逐维度评测"
for T in $TASKS; do
  # PITFALLS P1-5：backgen 需要 background/room/room_2/background.usda，
  # 该文件不在 g2op_if 资产闭包内（HDR 贴图在 ≠ 背景场景 USD 在）。缺则 fail-fast，别白跑 16 分钟。
  if [ "$T" = "g2op_robust_backgen_pick_block_color" ] && \
     [ ! -f /data/assets/background/room/room_2/background.usda ]; then
    echo "[!] 跳过 backgen：缺 /geniesim_assets/background/room/room_2/background.usda（见 PITFALLS P1-5）"
    echo "    补齐：为 backgen 单独准备资产目录并下载（不要在绑定 g2op_if release 的 /data/assets 上混装），"
    echo "    再把 background/room/ 挂到容器可见路径，然后单独重跑本维度的评测命令。"
    continue
  fi
  echo "===== RUN $T ($(date +%H:%M:%S)) ====="
  su - gpu -c "docker exec geniesim4 bash -lc '
    source /opt/ros/jazzy/setup.bash
    source /workspace/devel/setup.bash
    cd /workspace
    $CCLI benchmark run $T --infer-host=127.0.0.1:8999 \
      --benchmark.num_episode=1 --benchmark.record=false --app.headless=true
  '" > "$LOG/robust_${T}.log" 2>&1
  rc=$?
  echo "[*] $T exit=$rc，统计："
  python3 - "$T" <<'PY'
import glob, json, os, sys
task = sys.argv[1].replace('g2op_robust_', '').replace('_pick_block_color', '')
outdir = f'/data/genie_sim/output/benchmark/table_task_1_g2_op_{task}/pick_block_color'
files = sorted(glob.glob(os.path.join(outdir, 'evaluate_ret_*.json')), key=os.path.getmtime)
if not files:
    print(f'  [-] 无结果文件：{outdir}'); sys.exit(0)
d = json.load(open(files[-1])); st = d['statistics']
print(f"  {os.path.basename(files[-1])} | run_complete={st.get('run_complete')} | avg={st.get('average')} | counts={st.get('episode_counts')} | steps={st.get('weighted_step_scores')}")
PY
done

echo "[3/3] 全部维度完成，汇总见 /data/logs/robust_*.log 与 output/benchmark/table_task_1_g2_op_*/"
