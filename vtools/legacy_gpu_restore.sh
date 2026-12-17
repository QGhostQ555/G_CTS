#!/system/bin/sh
# 恢复旧版 G_CTS 遗留的 GPU 原值记录（不依赖旧 /data/powercfg.sh）
# 用法：legacy_gpu_restore.sh restore_gpu | restore_gpu_freq
# 兼容旧版 /data/powercfg.sh 的 restore_gpu / restore_gpu_freq 接口与输出口径。

SD="${SD:-/sdcard/Android/MW_CpuSpeedController}"
KGSL_DIR="${KGSL_DIR:-/sys/class/kgsl/kgsl-3d0}"
IDLE_NODE="$KGSL_DIR/idle_timer"
FREQ_DIR="$KGSL_DIR/devfreq"
FREQ_MIN="$FREQ_DIR/min_freq"
FREQ_MAX="$FREQ_DIR/max_freq"
IDLE_TIMER_READBACK_TOLERANCE_MS=10

timer_values_match() {
  actual=$1
  expected=$2
  case "$actual:$expected" in
    *[!0-9:]*|:*|*:) return 2 ;;
  esac
  actual=$(printf '%s' "$actual" | sed 's/^0*//')
  expected=$(printf '%s' "$expected" | sed 's/^0*//')
  actual=${actual:-0}
  expected=${expected:-0}
  delta=$((actual - expected))
  [ "$delta" -ge 0 ] || delta=$((-delta))
  [ "$delta" -le "$IDLE_TIMER_READBACK_TOLERANCE_MS" ]
}

gpu_idle_restore() {
  if [ ! -s "$SD/gpu_idle_timer.orig" ]; then
    echo "unchanged|没有已接管的 GPU idle_timer 原值"
    return 0
  fi
  if [ ! -e "$IDLE_NODE" ]; then
    echo "unavailable|未发现 KGSL idle_timer 节点（非 KGSL 设备或驱动未导出），无需恢复"
    rm -f "$SD/gpu_idle_timer.orig" "$SD/gpu_idle_timer.unsupported" 2>/dev/null
    return 0
  fi
  if [ ! -r "$IDLE_NODE" ] || [ ! -w "$IDLE_NODE" ]; then
    echo "unavailable|KGSL idle_timer 节点不可读写，跳过恢复"
    return 0
  fi
  original=$(cat "$SD/gpu_idle_timer.orig" 2>/dev/null | tr -d '\r\n ')
  if [ -z "$original" ]; then
    echo "failed|无法读取已保存的原始值"
    return 1
  fi
  case "$original" in
    *[!0-9]*)
      echo "failed|已保存的 GPU idle_timer 原值格式无效：$original"
      return 1
      ;;
  esac
  if ! printf '%s\n' "$original" > "$IDLE_NODE"; then
    readback=$(tr -d '\r\n ' < "$IDLE_NODE" 2>/dev/null)
    echo "failed|内核拒绝恢复原值 ${original} ms；当前读回=${readback:-<unreadable>} ms"
    return 1
  fi
  readback=$(tr -d '\r\n ' < "$IDLE_NODE" 2>/dev/null)
  if timer_values_match "$readback" "$original"; then
    rm -f "$SD/gpu_idle_timer.orig" "$SD/gpu_idle_timer.unsupported"
    if [ "$readback" = "$original" ]; then
      echo "restored|已恢复首次接管前的值 ${original} ms"
    else
      echo "restored|已恢复原值 ${original} ms；内核量化读回 ${readback} ms"
    fi
    return 0
  fi
  echo "failed|恢复原值 ${original} ms 后读回 ${readback:-<unreadable>} ms；超出 ${IDLE_TIMER_READBACK_TOLERANCE_MS} ms 误差"
  return 1
}

gpu_freq_wait_readback() {
  wait_node=$1
  wait_value=$2
  wait_tries=0
  while [ "$wait_tries" -lt 20 ]; do
    [ "$(cat "$wait_node" 2>/dev/null)" = "$wait_value" ] && return 0
    sleep 0.05
    wait_tries=$((wait_tries + 1))
  done
  return 1
}

gpu_freq_write_pair_raw() {
  target_min=$1
  target_max=$2
  current_min=$(cat "$FREQ_MIN" 2>/dev/null)
  current_max=$(cat "$FREQ_MAX" 2>/dev/null)
  case "$current_min:$current_max:$target_min:$target_max" in
    *[!0-9:]*|:*|*::*|*:) return 1 ;;
  esac
  if [ "$target_min" -gt "$current_max" ]; then
    first_node=$FREQ_MAX; first_value=$target_max
    second_node=$FREQ_MIN; second_value=$target_min
  elif [ "$target_max" -lt "$current_min" ]; then
    first_node=$FREQ_MIN; first_value=$target_min
    second_node=$FREQ_MAX; second_value=$target_max
  else
    first_node=$FREQ_MAX; first_value=$target_max
    second_node=$FREQ_MIN; second_value=$target_min
  fi
  printf '%s\n' "$first_value" > "$first_node" 2>/dev/null || return 1
  gpu_freq_wait_readback "$first_node" "$first_value" || return 1
  printf '%s\n' "$second_value" > "$second_node" 2>/dev/null || return 1
  gpu_freq_wait_readback "$second_node" "$second_value"
}

gpu_freq_restore() {
  original_file="$SD/gpu_freq.orig"
  if [ ! -s "$original_file" ]; then
    echo "unchanged|没有已接管的 GPU 频率上下限"
    return 0
  fi
  if [ ! -r "$FREQ_MIN" ] || [ ! -w "$FREQ_MIN" ] ||
     [ ! -r "$FREQ_MAX" ] || [ ! -w "$FREQ_MAX" ]; then
    echo "unavailable|KGSL GPU devfreq 上下限不可读写（非 KGSL 设备或驱动未导出），无需恢复"
    rm -f "$original_file" 2>/dev/null
    return 0
  fi
  IFS='|' read -r original_min original_max < "$original_file"
  case "$original_min:$original_max" in
    *[!0-9:]*|:*|*:)
      echo "failed|已保存的 GPU 原始上下限格式无效"
      return 1
      ;;
  esac
  if gpu_freq_write_pair_raw "$original_min" "$original_max"; then
    rm -f "$original_file"
    echo "restored|已恢复首次接管前的 GPU 频率上下限"
    return 0
  fi
  echo "failed|恢复 GPU 原始上下限失败；当前读回 $(cat "$FREQ_MIN" 2>/dev/null)/$(cat "$FREQ_MAX" 2>/dev/null) Hz"
  return 1
}

case "${1:-}" in
  restore_gpu) gpu_idle_restore ;;
  restore_gpu_freq) gpu_freq_restore ;;
  *)
    echo "用法: legacy_gpu_restore.sh restore_gpu | restore_gpu_freq" >&2
    exit 2
    ;;
esac
