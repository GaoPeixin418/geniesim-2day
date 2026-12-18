#!/usr/bin/env bash
# day3_capture_visuals.sh — 补拍「仿真真实运行画面」（面试展示用视觉证据）
#
# 背景：Day1/Day2 所有评测都用 --benchmark.record=false（省时间 + 省显存），
#       --app.headless=true，因此 experiments/ 里只有评分 JSON 和日志文本，
#       没有任何真实渲染画面。这不是 bug，是当时的取舍，但交付上是个缺口。
#
# 目的：用 --benchmark.record=true 跑一个最小 episode，让平台自己录渲染帧/视频，
#       产出的图片就是「真正运行、测试时的图片记录」。脚本是探测式的：
#       不假设产物路径和格式，跑完用 find 找新增媒体文件并打包，让实际结果说话。
#
# 用法（宿主机 root，实例开机后）：
#   bash /data/day2_recover.sh          # 先起容器 + 推理服务（幂等）
#   bash /data/day3_capture_visuals.sh
#   # 然后把 /data/visuals.tar.gz 拉回本地
set -uo pipefail
LOG=/data/logs; mkdir -p "$LOG" /data/visuals
CCLI=/home/isaac-sim/.local/bin/geniesim
TASK=g2op_if_pick_block_color
OUT=/data/genie_sim/output/benchmark
STAMP=$(date +%Y%m%d_%H%M%S)
MEDIA='-iname *.png -o -iname *.jpg -o -iname *.jpeg -o -iname *.mp4 -o -iname *.gif -o -iname *.webp -o -iname *.avi -o -iname *.npy'

echo "[1/4] 环境检查"
docker ps --format '{{.Names}} | {{.Status}}' | grep -q '^geniesim4 | Up' || {
  echo "[-] 容器未运行，先执行 bash /data/day2_recover.sh"; exit 1; }
docker exec geniesim4 bash -lc "$CCLI benchmark check-inference --infer-host=127.0.0.1:8999" \
  > "$LOG/capture_check.log" 2>&1 || {
  echo "[-] 推理服务不可用："; tail -12 "$LOG/capture_check.log"; exit 1; }
echo "[+] check-inference PASS"

echo "[2/4] 评测前媒体文件快照"
eval "find \"$OUT\" \( $MEDIA \) 2>/dev/null | sort" > "$LOG/capture_before.txt"
echo "    已有媒体文件 $(wc -l < "$LOG/capture_before.txt") 个"

echo "[3/4] record=true 最小评测（1 episode，尽可能少占时间）"
su - gpu -c "docker exec geniesim4 bash -lc '
  source /opt/ros/jazzy/setup.bash
  source /workspace/devel/setup.bash
  cd /workspace
  $CCLI benchmark run $TASK --infer-host=127.0.0.1:8999 \
    --benchmark.num_episode=1 --benchmark.num_instances=1 \
    --benchmark.record=true --app.headless=true
'" > "$LOG/capture_run_$STAMP.log" 2>&1
echo "    exit=$? | 日志 $LOG/capture_run_$STAMP.log"
echo "    日志尾部："; tail -6 "$LOG/capture_run_$STAMP.log"

echo "[4/4] 找新增画面并打包"
eval "find \"$OUT\" \( $MEDIA \) 2>/dev/null | sort" > "$LOG/capture_after.txt"
comm -13 "$LOG/capture_before.txt" "$LOG/capture_after.txt" > "$LOG/capture_new.txt"
N=$(wc -l < "$LOG/capture_new.txt")
echo "=== 新增媒体文件 $N 个 ==="
cat "$LOG/capture_new.txt"

# 保持原目录结构拷进 /data/visuals，附带日志与评分结果作为「同一次运行」的证据
rm -rf /data/visuals/* 2>/dev/null || true
mkdir -p /data/visuals/frames /data/visuals/selected
while IFS= read -r f; do
  [ -z "$f" ] && continue
  rel=${f#"$OUT"/}
  mkdir -p "/data/visuals/frames/$(dirname "$rel")"
  cp "$f" "/data/visuals/frames/$rel"
done < "$LOG/capture_new.txt"

# 等间隔挑最多 12 张代表帧（时间线：场景初始化 → 接近 → 抓取 → 结果），
# 避免把几百 MB 原始帧塞进 GitHub；全部帧仍留在 frames/ 供本地挑选。
python3 - <<'PY'
import glob, os, shutil
imgs = sorted(glob.glob('/data/visuals/frames/**/*', recursive=True))
imgs = [p for p in imgs if os.path.isfile(p) and p.lower().endswith(('.png','.jpg','.jpeg','.webp'))]
if imgs:
    n = min(12, len(imgs))
    idx = [round(i*(len(imgs)-1)/(n-1)) for i in range(n)] if n > 1 else [0]
    for k, i in enumerate(idx):
        shutil.copy(imgs[i], f'/data/visuals/selected/frame_{k:02d}{os.path.splitext(imgs[i])[1]}')
    print(f'[=] 精选 {n} 张代表帧（共 {len(imgs)} 张）')
PY
cp "$LOG/capture_run_$STAMP.log" /data/visuals/run.log
cp "$LOG/capture_check.log" /data/visuals/check_inference.log
cp "$LOG/capture_new.txt" /data/visuals/frame_index.txt
find "$OUT" -name 'evaluate_ret_*.json' -newermt "-30 minutes" 2>/dev/null \
  | head -3 | while read -r j; do cp "$j" /data/visuals/; done
tar -czf /data/visuals.tar.gz -C /data visuals
echo "[=] 打包完成：/data/visuals.tar.gz ($(du -h /data/visuals.tar.gz | cut -f1))"

if [ "$N" -eq 0 ]; then
  echo "[!] 没有新增媒体文件：headless 下 record=true 可能不落盘，或产物不在 output/benchmark 下。"
  echo "    诊断线索（日志中 record/render/video/save 相关行）："
  grep -iE 'record|render|video|screenshot|save.*(image|frame)|\.png|\.mp4' \
    "$LOG/capture_run_$STAMP.log" | tail -20 || echo "    （无相关行）"
  echo "    全盘最近 30 分钟的媒体文件："
  eval "find /data/genie_sim /data/logs /tmp \( $MEDIA \) -newermt '-30 minutes' 2>/dev/null | head -30"
  echo "    备选：改用 Isaac Sim viewport 抓帧或放宽 headless，见 docs/TECHNICAL_REPORT.md §8。"
fi
