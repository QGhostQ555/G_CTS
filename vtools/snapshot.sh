#!/system/bin/sh
# G_CTS 接管前原始状态快照与还原
# 用法：snapshot.sh take [--force] | restore [--quiet] | status
#
# 快照文件：$SD/snapshot/sysfs.snap（每行 path|value，头部注释记录 boot_id 与时间）
# take    ：在守护进程首次应用配置前保存 cpufreq / uclamp / cpuset / sched / I/O / CPUIdle 等原始值；
#           同一 boot_id 已有快照时保留原快照，除非传 --force。
# restore ：把快照写回 sysfs（节点缺失/不可写跳过，写失败或读回不一致记录在结果里）。
# status  ：打印当前快照状态。

SD="${GCTS_SD:-/sdcard/Android/MW_CpuSpeedController}"
S="${GCTS_SYSROOT:-}"
SNAP_DIR="$SD/snapshot"
SNAP_FILE="$SNAP_DIR/sysfs.snap"

boot_id() {
  cat "$S/proc/sys/kernel/random/boot_id" 2>/dev/null | tr -d '\r\n'
}

snap_node() {
  path="$1"
  [ -r "$path" ] || return 0
  val="$(cat "$path" 2>/dev/null | tr -d '\r\n' | sed 's/[[:space:]]*$//')"
  [ -n "$val" ] || return 0
  printf '%s|%s\n' "$path" "$val"
}

snap_scheduler() {
  qdir="$1"
  path="$qdir/scheduler"
  [ -r "$path" ] || return 0
  raw="$(cat "$path" 2>/dev/null | tr -d '\r\n')"
  active=""
  for tok in $raw; do
    case "$tok" in
      \[*\])
        active="${tok#\[}"
        active="${active%\]}"
        break
        ;;
    esac
  done
  if [ -z "$active" ]; then
    # 非标准节点没有方括号标记时退化为取第一个词
    set -- $raw
    active="${1:-}"
  fi
  [ -n "$active" ] || return 0
  printf '%s|%s\n' "$path" "$active"
}

collect_all() {
  # cpufreq：先 max 后 min 再 governor（还原顺序即先抬上限、再压下限、最后恢复调速器）
  for pdir in "$S"/sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$pdir" ] || continue
    snap_node "$pdir/scaling_max_freq"
    snap_node "$pdir/scaling_min_freq"
    snap_node "$pdir/scaling_governor"
    for gov in walt schedutil; do
      for param in up_rate_limit_us down_rate_limit_us; do
        snap_node "$pdir/$gov/$param"
      done
    done
    snap_node "$pdir/up_rate_limit_us"
    snap_node "$pdir/down_rate_limit_us"
  done
  for f in "$S"/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_min_freq_limit; do
    snap_node "$f"
  done

  # uclamp / cpuctl（top-app、foreground、background 三组及根组）
  for f in \
    "$S"/dev/cpuctl/cpu.uclamp.min \
    "$S"/dev/cpuctl/cpu.uclamp.latency_sensitive \
    "$S"/dev/cpuctl/cpu.uclamp.sched_boost_no_override \
    "$S"/dev/cpuctl/cpu.shares \
    "$S"/dev/cpuctl/top-app/cpu.uclamp.min \
    "$S"/dev/cpuctl/top-app/cpu.uclamp.max \
    "$S"/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive \
    "$S"/dev/cpuctl/top-app/cpu.uclamp.sched_boost_no_override \
    "$S"/dev/cpuctl/top-app/cpu.shares \
    "$S"/dev/cpuctl/foreground/cpu.uclamp.min \
    "$S"/dev/cpuctl/foreground/cpu.uclamp.max \
    "$S"/dev/cpuctl/foreground/cpu.shares \
    "$S"/dev/cpuctl/background/cpu.uclamp.min \
    "$S"/dev/cpuctl/background/cpu.uclamp.max \
    "$S"/dev/cpuctl/background/cpu.shares \
    "$S"/dev/stune/schedtune.boost \
    "$S"/dev/stune/schedtune.prefer_idle \
    "$S"/dev/stune/top-app/schedtune.boost \
    "$S"/dev/stune/top-app/schedtune.prefer_idle \
    "$S"/dev/stune/top-app/schedtune.sched_boost_no_override; do
    snap_node "$f"
  done

  # cpuset 分组
  for grp in top-app foreground background system-background restricted; do
    snap_node "$S/dev/cpuset/$grp/cpus"
  done

  # 内核调度参数 / EAS / 网络 / CPUIdle
  for f in \
    "$S"/proc/sys/kernel/sched_min_granularity_ns \
    "$S"/proc/sys/kernel/sched_wakeup_granularity_ns \
    "$S"/proc/sys/kernel/sched_nr_migrate \
    "$S"/proc/sys/kernel/sched_schedstats \
    "$S"/proc/sys/kernel/sched_migration_cost_ns \
    "$S"/proc/sys/kernel/sched_energy_aware \
    "$S"/proc/sys/net/busy_read \
    "$S"/sys/devices/system/cpu/eas/enable \
    "$S"/sys/devices/system/cpu/cpuidle/current_governor; do
    snap_node "$f"
  done

  # 系统参数补全（sys_tune.sh）覆盖的节点：VM / WALT / 网络
  for f in \
    "$S"/proc/sys/vm/swappiness \
    "$S"/proc/sys/vm/dirty_ratio \
    "$S"/proc/sys/vm/dirty_background_ratio \
    "$S"/proc/sys/vm/extra_free_kbytes \
    "$S"/proc/sys/vm/watermark_scale_factor \
    "$S"/proc/sys/walt/sched_ravg_window \
    "$S"/proc/sys/walt/sched_init_task_load \
    "$S"/proc/sys/walt/sched_upmigrate \
    "$S"/proc/sys/walt/sched_downmigrate \
    "$S"/proc/sys/net/ipv4/tcp_congestion_control \
    "$S"/proc/sys/net/ipv4/tcp_fastopen \
    "$S"/proc/sys/net/ipv4/tcp_rmem \
    "$S"/proc/sys/net/ipv4/tcp_wmem; do
    snap_node "$f"
  done

  # CPUIdle 各状态 disable（sys_tune.sh 在性能/极速档可能禁用最深 state）
  for f in "$S"/sys/devices/system/cpu/cpu[0-9]*/cpuidle/state*/disable; do
    snap_node "$f"
  done

  # 块设备 I/O 队列（scheduler 记录当前生效项 + 队列参数）
  for qdir in "$S"/sys/block/*/queue; do
    [ -d "$qdir" ] || continue
    snap_scheduler "$qdir"
    snap_node "$qdir/iostats"
    snap_node "$qdir/nomerges"
    snap_node "$qdir/read_ahead_kb"
    snap_node "$qdir/nr_requests"
    snap_node "$qdir/rq_affinity"
  done
}

cmd_take() {
  force=0
  [ "$1" = "--force" ] && force=1
  mkdir -p "$SNAP_DIR" || { echo "snapshot: 无法创建 $SNAP_DIR"; return 1; }
  cur_boot="$(boot_id)"
  if [ -s "$SNAP_FILE" ] && [ "$force" -eq 0 ]; then
    old_boot="$(sed -n 's/^# boot_id=//p' "$SNAP_FILE" | head -n1 | tr -d '\r')"
    # boot_id 任一缺失时也保留已有快照，避免把已接管后的值误存成原始值
    if [ -z "$cur_boot" ] || [ -z "$old_boot" ] || [ "$old_boot" = "$cur_boot" ]; then
      echo "snapshot: 本次启动已有接管前快照，保留 $SNAP_FILE"
      return 0
    fi
  fi
  tmp="$SNAP_FILE.tmp.$$"
  {
    printf '# GCTS_SNAPSHOT v1\n'
    printf '# boot_id=%s\n' "$cur_boot"
    printf '# taken_at=%s\n' "$(date +%s 2>/dev/null)"
    collect_all
  } > "$tmp" || { rm -f "$tmp"; echo "snapshot: 写入快照失败"; return 1; }
  mv -f "$tmp" "$SNAP_FILE" || { rm -f "$tmp"; echo "snapshot: 提交快照失败"; return 1; }
  count=0
  while IFS= read -r line; do
    case "$line" in ''|'#'*) ;; *) count=$((count + 1)) ;; esac
  done < "$SNAP_FILE"
  echo "snapshot: 已保存接管前原始状态（$count 项）→ $SNAP_FILE"
  return 0
}

# 返回值：0 成功；1 写入失败（或调度器未切换）；2 节点缺失跳过；
#         3 已写入但读回值不同（如内核钳制）；4 节点存在但不可写（权限/只读/内核拒绝）跳过
restore_one() {
  path="$1"
  val="$2"
  [ -e "$path" ] || return 2
  [ -w "$path" ] || return 2
  # 注意重定向顺序：先 2>/dev/null 再 > path，否则 shell 打开 path 失败时的报错会漏到日志
  if ! printf '%s' "$val" 2>/dev/null > "$path"; then
    # 部分内核把 cpufreq/uclamp 节点设为 0444（或 root 域被拒）；尝试临时放开权限后重试
    old_mode="$(stat -c %a "$path" 2>/dev/null)"
    chmod 0644 "$path" 2>/dev/null
    if ! printf '%s' "$val" 2>/dev/null > "$path"; then
      [ -n "$old_mode" ] && chmod "$old_mode" "$path" 2>/dev/null
      return 4
    fi
    [ -n "$old_mode" ] && chmod "$old_mode" "$path" 2>/dev/null
  fi
  case "$path" in
    */queue/scheduler)
      raw="$(cat "$path" 2>/dev/null | tr -d '\r\n')"
      case "$raw" in
        "$val") return 0 ;;
      esac
      case " $raw " in
        *"[$val]"*) return 0 ;;
        *) return 1 ;;
      esac
      ;;
  esac
  if [ -r "$path" ]; then
    cur="$(cat "$path" 2>/dev/null | tr -d '\r\n')"
    [ "$cur" = "$val" ] || return 3
  fi
  return 0
}

cmd_restore() {
  quiet=0
  [ "$1" = "--quiet" ] && quiet=1
  if [ ! -s "$SNAP_FILE" ]; then
    [ "$quiet" -eq 0 ] && echo "snapshot: 无接管前快照，跳过还原"
    return 0
  fi
  ok=0; skip=0; warn=0; fail=0; denied=0
  failed_list=""
  denied_list=""
  while IFS='|' read -r path val; do
    case "$path" in ''|'#'*) continue ;; esac
    restore_one "$path" "$val"
    rc=$?
    case "$rc" in
      0) ok=$((ok + 1)) ;;
      2) skip=$((skip + 1)) ;;
      3) warn=$((warn + 1)) ;;
      4) denied=$((denied + 1)); denied_list="$denied_list $path" ;;
      *) fail=$((fail + 1)); failed_list="$failed_list $path" ;;
    esac
  done < "$SNAP_FILE"
  if [ "$quiet" -eq 0 ]; then
    echo "snapshot: 原始状态还原完成 ok=$ok skip=$skip warn=$warn fail=$fail"
    [ "$warn" -gt 0 ] && echo "snapshot: 已写入但读回不同（可能被内核钳制，不计失败）"
    [ "$denied" -gt 0 ] && echo "snapshot: 跳过不可写节点 $denied 项（权限/只读/内核拒绝）：$denied_list"
    [ "$fail" -gt 0 ] && echo "snapshot: 以下节点还原失败：$failed_list"
  fi
  [ "$fail" -eq 0 ]
}

cmd_status() {
  if [ -s "$SNAP_FILE" ]; then
    count=0
    while IFS= read -r line; do
      case "$line" in ''|'#'*) ;; *) count=$((count + 1)) ;; esac
    done < "$SNAP_FILE"
    echo "snapshot: 存在（$count 项）$SNAP_FILE"
    sed -n 's/^# boot_id=/boot_id=/p; s/^# taken_at=/taken_at=/p' "$SNAP_FILE" | tr -d '\r'
  else
    echo "snapshot: 无接管前快照（$SNAP_FILE）"
  fi
}

case "${1:-status}" in
  take)
    shift
    cmd_take "$@"
    ;;
  restore)
    shift
    cmd_restore "$@"
    ;;
  status)
    cmd_status
    ;;
  *)
    echo "用法: snapshot.sh take [--force] | restore [--quiet] | status" >&2
    exit 2
    ;;
esac
