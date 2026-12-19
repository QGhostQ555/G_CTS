#!/system/bin/sh
# G_CTS 系统参数补全：I/O 队列、VM/内存、WALT、网络、CPUIdle（按当前档位）
# 用法：sys_tune.sh apply [mode] | status
#
# 说明：
# - 守护进程 MW_CpuSpeedController 只负责 config.ini 里的既有键；本脚本补齐其无法写入的节点。
# - 所有写入均为 best-effort：节点不存在/不可写自动跳过，不报错。
# - 写入前请确保 snapshot.sh 已采集原始值（service.sh 在快照之后调用；powercfg.sh 仅在本次开机快照已存在时触发）。
# - 配置：$SD/sys_tune.conf（enabled/io/vm/walt/net/cpuidle，默认全部开启）
# - CPUIdle：performance/fast 档禁用每 CPU 最深 idle state，powersave/balance 恢复启用。
# - 日志：$SD/service.log，行首 [systune] 前缀。

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
if [ "$SCRIPT_DIR" = "." ]; then
  MODDIR=".."
else
  MODDIR=${SCRIPT_DIR%/vtools}
fi
SD="${GCTS_SD:-/sdcard/Android/MW_CpuSpeedController}"
S="${GCTS_SYSROOT:-}"
SERVICE_LOG="$SD/service.log"
CONF_FILE="$SD/sys_tune.conf"
STATE_FILE="$SD/sys_tune.state"

log_tune() {
  mkdir -p "$SD" 2>/dev/null
  printf '[%s] [systune] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
}

ensure_conf() {
  [ -f "$CONF_FILE" ] && return 0
  mkdir -p "$SD" 2>/dev/null
  cat > "$CONF_FILE" <<'CONF'
# G_CTS 系统参数补全（默认开启；修改后下次切档/开机生效）
# io: read_ahead_kb/nr_requests/rq_affinity/nomerges/iostats
# vm: swappiness/dirty_ratio/dirty_background_ratio/extra_free_kbytes/watermark_scale_factor（按 RAM 分档）
# walt: sched_ravg_window/sched_init_task_load/sched_upmigrate/sched_downmigrate（仅 /proc/sys/walt 存在时）
# net: bbr（可用时）/tcp_fastopen/tcp_rmem/tcp_wmem
# cpuidle: performance/fast 档禁用最深 idle state
enabled=true
io=true
vm=true
walt=true
net=true
cpuidle=true
# 以下为全局默认值；可在任意键前加 "<mode>." 按档位覆盖，例如：
# powersave.read_ahead_kb=64
# fast.sched_ravg_window=10000000
# performance.cpuidle_disable_states=1
read_ahead_kb=128
nr_requests=128
rq_affinity=2
nomerges=2
iostats=0
sched_ravg_window=20000000
sched_init_task_load=10
sched_upmigrate=95
sched_downmigrate=85
tcp_fastopen=3
cpuidle_disable_states=1
CONF
}

load_conf() {
  ENABLED=1; OPT_IO=1; OPT_VM=1; OPT_WALT=1; OPT_NET=1; OPT_CPUIDLE=1
  [ -r "$CONF_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    k="${line%%=*}"; v="${line#*=}"
    k="$(printf '%s' "$k" | tr -d ' ')"; v="$(printf '%s' "$v" | tr -d ' ')"
    on=0
    case "$v" in true|TRUE|True|1|on|ON|yes|YES) on=1 ;; esac
    case "$k" in
      enabled) ENABLED=$on ;;
      io) OPT_IO=$on ;;
      vm) OPT_VM=$on ;;
      walt) OPT_WALT=$on ;;
      net) OPT_NET=$on ;;
      cpuidle) OPT_CPUIDLE=$on ;;
    esac
  done < "$CONF_FILE"
}

write_node() {
  path="$1"; val="$2"
  [ -e "$path" ] || return 1
  [ -w "$path" ] || return 1
  printf '%s' "$val" 2>/dev/null > "$path" || return 1
  return 0
}

conf_get() {
  key="$1"; def="$2"
  v="$(sed -n "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*//p" "$CONF_FILE" 2>/dev/null | tr -d ' "\r' | tail -n1)"
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$def"
}

# 档位覆盖优先：<mode>.<key> → <key> → 默认值
mode_get() {
  key="$1"; def="$2"
  v="$(sed -n "s/^[[:space:]]*${CUR_MODE}\.${key}[[:space:]]*=[[:space:]]*//p" "$CONF_FILE" 2>/dev/null | tr -d ' "\r' | tail -n1)"
  [ -n "$v" ] && { printf '%s' "$v"; return; }
  conf_get "$key" "$def"
}

apply_io() {
  ra="$(mode_get read_ahead_kb 128)"
  nr="$(mode_get nr_requests 128)"
  rq="$(mode_get rq_affinity 2)"
  nm="$(mode_get nomerges 2)"
  ist="$(mode_get iostats 0)"
  for q in "$S"/sys/block/*/queue; do
    [ -d "$q" ] || continue
    write_node "$q/read_ahead_kb" "$ra"
    write_node "$q/nr_requests" "$nr"
    write_node "$q/rq_affinity" "$rq"
    write_node "$q/nomerges" "$nm"
    write_node "$q/iostats" "$ist"
  done
}

apply_vm() {
  ram_kb="$(awk '/^MemTotal:/ {print $2; exit}' "$S/proc/meminfo" 2>/dev/null)"
  case "$ram_kb" in ''|*[!0-9]*) ram_kb=0 ;; esac
  if [ "$ram_kb" -gt 0 ] && [ "$ram_kb" -lt 6500000 ]; then
    SWAPPINESS=100; DIRTY_RATIO=20; DIRTY_BG=10; EXTRA_FREE=8192; WATERMARK=100
  elif [ "$ram_kb" -gt 0 ] && [ "$ram_kb" -lt 10000000 ]; then
    SWAPPINESS=80; DIRTY_RATIO=20; DIRTY_BG=5; EXTRA_FREE=12288; WATERMARK=100
  else
    SWAPPINESS=60; DIRTY_RATIO=20; DIRTY_BG=5; EXTRA_FREE=16384; WATERMARK=150
  fi
  write_node "$S/proc/sys/vm/swappiness" "$(mode_get swappiness "$SWAPPINESS")"
  write_node "$S/proc/sys/vm/dirty_ratio" "$(mode_get dirty_ratio "$DIRTY_RATIO")"
  write_node "$S/proc/sys/vm/dirty_background_ratio" "$(mode_get dirty_background_ratio "$DIRTY_BG")"
  write_node "$S/proc/sys/vm/extra_free_kbytes" "$(mode_get extra_free_kbytes "$EXTRA_FREE")"
  write_node "$S/proc/sys/vm/watermark_scale_factor" "$(mode_get watermark_scale_factor "$WATERMARK")"
}

apply_walt() {
  [ -d "$S/proc/sys/walt" ] || return 0
  write_node "$S/proc/sys/walt/sched_ravg_window" "$(mode_get sched_ravg_window 20000000)"
  write_node "$S/proc/sys/walt/sched_init_task_load" "$(mode_get sched_init_task_load 10)"
  write_node "$S/proc/sys/walt/sched_upmigrate" "$(mode_get sched_upmigrate 95)"
  write_node "$S/proc/sys/walt/sched_downmigrate" "$(mode_get sched_downmigrate 85)"
}

apply_net() {
  avail="$(cat "$S/proc/sys/net/ipv4/tcp_available_congestion_control" 2>/dev/null)"
  case " $avail " in
    *" bbr "*) write_node "$S/proc/sys/net/ipv4/tcp_congestion_control" bbr ;;
  esac
  write_node "$S/proc/sys/net/ipv4/tcp_fastopen" "$(mode_get tcp_fastopen 3)"
  write_node "$S/proc/sys/net/ipv4/tcp_rmem" "4096 131072 8388608"
  write_node "$S/proc/sys/net/ipv4/tcp_wmem" "4096 65536 4194304"
}

apply_cpuidle() {
  mode="$1"
  max_state=-1
  for d in "$S"/sys/devices/system/cpu/cpu0/cpuidle/state*; do
    [ -d "$d" ] || continue
    n="${d##*state}"
    case "$n" in ''|*[!0-9]*) continue ;; esac
    [ "$n" -gt "$max_state" ] && max_state="$n"
  done
  [ "$max_state" -ge 0 ] || return 0
  def_disable=0
  case "$mode" in performance|fast) def_disable=1 ;; esac
  disable_n="$(mode_get cpuidle_disable_states "$def_disable")"
  case "$disable_n" in ''|*[!0-9]*) disable_n=0 ;; esac
  [ "$disable_n" -gt "$max_state" ] && disable_n=$((max_state + 1))
  min_disabled=$((max_state - disable_n + 1))
  for cpu in "$S"/sys/devices/system/cpu/cpu[0-9]*; do
    [ -d "$cpu/cpuidle" ] || continue
    for d in "$cpu"/cpuidle/state*; do
      [ -d "$d" ] || continue
      n="${d##*state}"
      case "$n" in ''|*[!0-9]*) continue ;; esac
      if [ "$n" -ge "$min_disabled" ]; then
        write_node "$d/disable" 1
      else
        write_node "$d/disable" 0
      fi
    done
  done
}

cmd_apply() {
  mkdir -p "$SD" 2>/dev/null
  ensure_conf
  load_conf
  [ "$ENABLED" -eq 1 ] || return 0
  mode="${1:-$(tr -d '\r\n ' < "$SD/config.txt" 2>/dev/null)}"
  case "$mode" in powersave|balance|performance|fast) ;; *) mode=balance ;; esac
  CUR_MODE="$mode"
  [ "$OPT_IO" -eq 1 ] && apply_io
  [ "$OPT_VM" -eq 1 ] && apply_vm
  [ "$OPT_WALT" -eq 1 ] && apply_walt
  [ "$OPT_NET" -eq 1 ] && apply_net
  [ "$OPT_CPUIDLE" -eq 1 ] && apply_cpuidle "$mode"
  printf '%s|%s\n' "$mode" "$(date +%s 2>/dev/null)" > "$STATE_FILE.tmp" 2>/dev/null &&
    mv -f "$STATE_FILE.tmp" "$STATE_FILE" 2>/dev/null
  log_tune "已应用系统参数补全（模式 $mode）"
  return 0
}

cmd_status() {
  ensure_conf
  load_conf
  ram_kb="$(awk '/^MemTotal:/ {print $2; exit}' "$S/proc/meminfo" 2>/dev/null)"
  echo "sys_tune: enabled=$ENABLED io=$OPT_IO vm=$OPT_VM walt=$OPT_WALT net=$OPT_NET cpuidle=$OPT_CPUIDLE ram=${ram_kb:-?}kB last=$(cat "$STATE_FILE" 2>/dev/null | tr -d '\r\n')"
  q="$(ls -d "$S"/sys/block/*/queue 2>/dev/null | head -n1)"
  [ -n "$q" ] && echo "io: read_ahead_kb=$(cat "$q/read_ahead_kb" 2>/dev/null) nr_requests=$(cat "$q/nr_requests" 2>/dev/null) rq_affinity=$(cat "$q/rq_affinity" 2>/dev/null) nomerges=$(cat "$q/nomerges" 2>/dev/null) iostats=$(cat "$q/iostats" 2>/dev/null)"
  echo "vm: swappiness=$(cat "$S/proc/sys/vm/swappiness" 2>/dev/null) dirty_ratio=$(cat "$S/proc/sys/vm/dirty_ratio" 2>/dev/null) dirty_background_ratio=$(cat "$S/proc/sys/vm/dirty_background_ratio" 2>/dev/null) extra_free_kbytes=$(cat "$S/proc/sys/vm/extra_free_kbytes" 2>/dev/null) watermark_scale_factor=$(cat "$S/proc/sys/vm/watermark_scale_factor" 2>/dev/null)"
  echo "net: cc=$(cat "$S/proc/sys/net/ipv4/tcp_congestion_control" 2>/dev/null) fastopen=$(cat "$S/proc/sys/net/ipv4/tcp_fastopen" 2>/dev/null) rmem=$(cat "$S/proc/sys/net/ipv4/tcp_rmem" 2>/dev/null) wmem=$(cat "$S/proc/sys/net/ipv4/tcp_wmem" 2>/dev/null)"
  echo "walt: ravg_window=$(cat "$S/proc/sys/walt/sched_ravg_window" 2>/dev/null) init_task_load=$(cat "$S/proc/sys/walt/sched_init_task_load" 2>/dev/null) upmigrate=$(cat "$S/proc/sys/walt/sched_upmigrate" 2>/dev/null) downmigrate=$(cat "$S/proc/sys/walt/sched_downmigrate" 2>/dev/null)"
}

case "${1:-apply}" in
  apply) shift; cmd_apply "$@" ;;
  status) cmd_status ;;
  *) echo "用法: sys_tune.sh apply [mode] | status" >&2; exit 2 ;;
esac
