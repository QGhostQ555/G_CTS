#!/system/bin/sh
# G_CTS 电量感知自动降档：低电量自动切省电档，充电或电量回升后恢复
# 用法：battery_aware.sh watch | tick | status
#
# 规则（$SD/battery_aware.conf）：
# - enabled=true/false（默认 true，修改后无需重启，下一轮 tick 生效）
# - low_threshold=20（电量 ≤20% 时切到 target_mode）
# - restore_threshold=25（电量 ≥25% 或开始充电时恢复进入前档位，回差防抖）
# - target_mode=powersave
# - 息屏时交给 screen_aware.sh，本脚本清状态不抢档位
# - 温度保护接管期间让权；用户手动切档后进入 hold，等电量恢复/充电后重新监测
# - 日志：$SD/service.log，行首 [battery] 前缀

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
if [ "$SCRIPT_DIR" = "." ]; then
  MODDIR=".."
else
  MODDIR=${SCRIPT_DIR%/vtools}
fi
SD="${GCTS_SD:-/sdcard/Android/MW_CpuSpeedController}"
SERVICE_LOG="$SD/service.log"
PID_FILE="$SD/battery_aware.pid"
STATE_FILE="$SD/battery_aware.state"
CONF_FILE="$SD/battery_aware.conf"

POWERCFG="${GCTS_POWERCFG:-}"
if [ -z "$POWERCFG" ]; then
  if [ -f /data/powercfg.sh ]; then
    POWERCFG=/data/powercfg.sh
  elif [ -f "$MODDIR/vtools/powercfg.sh" ]; then
    POWERCFG="$MODDIR/vtools/powercfg.sh"
  fi
fi

log_batt() {
  mkdir -p "$SD" 2>/dev/null
  printf '[%s] [battery] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
}

current_mode() {
  m="$(tr -d '\r\n ' < "$SD/config.txt" 2>/dev/null)"
  case "$m" in
    powersave|balance|performance|fast) printf '%s' "$m" ;;
    *) printf '' ;;
  esac
}

file_mtime() {
  stat -c %Y "$1" 2>/dev/null || date +%s 2>/dev/null
}

ensure_conf() {
  [ -f "$CONF_FILE" ] && return 0
  mkdir -p "$SD" 2>/dev/null
  cat > "$CONF_FILE" <<'CONF'
# G_CTS 电量感知自动降档（默认开启，可在 WebUI 设置页关闭）
# 电量 ≤ low_threshold 时切到 target_mode；充电或 ≥ restore_threshold 时恢复原档位
enabled=true
low_threshold=20
restore_threshold=25
target_mode=powersave
poll_interval=30
CONF
}

load_conf() {
  ENABLED=1
  LOW=20; RESTORE=25; TARGET=powersave; POLL=30
  [ -r "$CONF_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    k="${line%%=*}"; v="${line#*=}"
    k="$(printf '%s' "$k" | tr -d ' ')"; v="$(printf '%s' "$v" | tr -d ' ')"
    case "$k" in
      enabled)
        case "$v" in
          true|TRUE|True|1|on|ON|yes|YES) ENABLED=1 ;;
          *) ENABLED=0 ;;
        esac
        ;;
      low_threshold) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 1 ] && [ "$v" -le 90 ] && LOW="$v" ;; esac ;;
      restore_threshold) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 1 ] && [ "$v" -le 100 ] && RESTORE="$v" ;; esac ;;
      target_mode) case "$v" in powersave|balance|performance|fast) TARGET="$v" ;; esac ;;
      poll_interval) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 5 ] && [ "$v" -le 300 ] && POLL="$v" ;; esac ;;
    esac
  done < "$CONF_FILE"
  [ "$RESTORE" -gt "$LOW" ] || RESTORE=$((LOW + 5))
  [ "$RESTORE" -le 100 ] || RESTORE=100
}

switch_mode() {
  target="$1"
  [ -n "$POWERCFG" ] && [ -f "$POWERCFG" ] || return 1
  out="$(sh "$POWERCFG" "$target" 2>&1)"
  rc=$?
  [ -n "$out" ] && printf '%s\n' "$out" >> "$SERVICE_LOG"
  [ "$rc" -eq 0 ] || return 1
  [ "$(current_mode)" = "$target" ]
}

read_capacity() {
  if [ -n "${GCTS_CAP_OVERRIDE:-}" ]; then
    printf '%s' "$GCTS_CAP_OVERRIDE"
    return 0
  fi
  for f in /sys/class/power_supply/battery/capacity /sys/class/power_supply/bms/capacity; do
    [ -r "$f" ] || continue
    v="$(tr -d '\r\n ' < "$f" 2>/dev/null)"
    case "$v" in ''|*[!0-9]*) continue ;; esac
    printf '%s' "$v"
    return 0
  done
  printf ''
}

is_charging() {
  if [ -n "${GCTS_CHARGING_OVERRIDE:-}" ]; then
    [ "$GCTS_CHARGING_OVERRIDE" = 1 ] && return 0 || return 1
  fi
  for f in /sys/class/power_supply/battery/status /sys/class/power_supply/bms/status; do
    [ -r "$f" ] || continue
    s="$(tr -d '\r\n ' < "$f" 2>/dev/null)"
    case "$s" in
      Charging|charging|Full|full|CHARGING|FULL) return 0 ;;
    esac
  done
  return 1
}

read_state() {
  s_applied=""; s_prev=""; s_mtime=0; s_hold=0
  [ -f "$STATE_FILE" ] || return 0
  state="$(cat "$STATE_FILE" 2>/dev/null | tr -d '\r\n')"
  [ -n "$state" ] || return 0
  a="${state%%|*}"; rest="${state#*|}"
  b="${rest%%|*}"; c="${rest#*|}"
  if [ "$a" = hold ]; then
    s_hold=1; s_prev="$b"; s_mtime="$c"
  else
    s_applied="$a"; s_prev="$b"; s_mtime="$c"
  fi
  case "$s_mtime" in ''|*[!0-9]*) s_mtime=0 ;; esac
}

write_state() {
  printf '%s|%s|%s\n' "$1" "$2" "$3" > "$STATE_FILE.tmp" 2>/dev/null &&
    mv -f "$STATE_FILE.tmp" "$STATE_FILE" 2>/dev/null
}

screen_off() {
  st="$(cat "$SD/screen_state.last" 2>/dev/null | tr -d '\r\n ')"
  [ "$st" = off ]
}

screen_settling() {
  [ -f "$SD/screen_state.last" ] || return 1
  lm="$(file_mtime "$SD/screen_state.last")"
  now="$(date +%s 2>/dev/null)"
  case "$lm" in ''|*[!0-9]*) return 1 ;; esac
  case "$now" in ''|*[!0-9]*) return 1 ;; esac
  [ $((now - lm)) -lt 3 ]
}

restore_prev() {
  reason="$1"
  if [ -n "$s_prev" ] && [ "$s_prev" != "$cur" ]; then
    if switch_mode "$s_prev"; then
      log_batt "$reason：$cur → 恢复 $s_prev"
    else
      log_batt "$reason：恢复 $s_prev 失败，保持 $cur"
    fi
  fi
  rm -f "$STATE_FILE"
}

load_conf_cached() {
  m="$(stat -c %Y "$CONF_FILE" 2>/dev/null)"
  if [ "$CONF_LOADED" = 1 ] && [ -n "$m" ] && [ "$m" = "$CONF_MTIME" ]; then return 0; fi
  load_conf
  CONF_MTIME="$m"
  CONF_LOADED=1
}
tick() {
  mkdir -p "$SD" 2>/dev/null
  ensure_conf
  load_conf_cached
  if [ "$ENABLED" -ne 1 ]; then
    [ -f "$STATE_FILE" ] && rm -f "$STATE_FILE"
    return 0
  fi
  if screen_off; then
    if [ -f "$STATE_FILE" ]; then
      rm -f "$STATE_FILE"
      log_batt "息屏：清除电量接管状态（档位交给屏幕状态感知）"
    fi
    return 0
  fi
  screen_settling && return 0
  # 温度保护优先，保留状态暂不动作
  if [ -s "$SD/thermal_guard.state" ]; then
    return 0
  fi
  cap="$(read_capacity)"
  case "$cap" in ''|*[!0-9]*) return 0 ;; esac
  cur="$(current_mode)"
  [ -n "$cur" ] || return 0
  cur_mtime="$(file_mtime "$SD/config.txt")"
  case "$cur_mtime" in ''|*[!0-9]*) cur_mtime=0 ;; esac
  read_state

  # 接管期间被手动切档：进入 hold，等电量恢复/充电后再重新监测
  if [ -n "$s_applied" ] && [ -n "$s_mtime" ] && [ "$cur_mtime" -gt $((s_mtime + 1)) ] && [ "$cur" != "$s_applied" ]; then
    log_batt "检测到手动切档（${s_applied:-?} → $cur），暂停电量接管至电量恢复/充电"
    write_state hold "$cur" "$cur_mtime"
    return 0
  fi
  if [ "$s_hold" -eq 1 ]; then
    if is_charging || [ "$cap" -ge "$RESTORE" ]; then
      rm -f "$STATE_FILE"
      log_batt "电量恢复（${cap}%）或充电中，重新启用电量监测"
    fi
    return 0
  fi

  if is_charging; then
    if [ -n "$s_applied" ]; then
      if [ "$cur" = "$s_applied" ]; then
        restore_prev "充电中（${cap}%）"
      else
        log_batt "充电中：档位已被修改（当前 $cur），不恢复 ${s_prev:-原档位}"
        rm -f "$STATE_FILE"
      fi
    fi
    return 0
  fi

  if [ "$cap" -le "$LOW" ]; then
    [ -n "$s_applied" ] && return 0
    if [ "$cur" = "$TARGET" ]; then
      write_state "$TARGET" "$TARGET" "$cur_mtime"
      return 0
    fi
    if switch_mode "$TARGET"; then
      m2="$(file_mtime "$SD/config.txt")"
      write_state "$TARGET" "$cur" "$m2"
      log_batt "电量 ${cap}% ≤ ${LOW}%：$cur → $TARGET（记录原档位 $cur）"
    else
      log_batt "电量 ${cap}% ≤ ${LOW}%：切换 $TARGET 失败，保持 $cur"
    fi
    return 0
  fi

  if [ "$cap" -ge "$RESTORE" ] && [ -n "$s_applied" ]; then
    if [ "$cur" = "$s_applied" ]; then
      restore_prev "电量回升至 ${cap}%"
    else
      log_batt "电量回升：档位已被修改（当前 $cur），不恢复 ${s_prev:-原档位}"
      rm -f "$STATE_FILE"
    fi
  fi
}

watch_loop() {
  mkdir -p "$SD" 2>/dev/null
  printf '%s\n' "$$" > "$PID_FILE" 2>/dev/null
  trap 'rm -f "$PID_FILE" 2>/dev/null' 0
  log_batt "电量感知自动降档服务已启动（pid $$）"
  while :; do
    tick
    if [ "$ENABLED" -eq 1 ]; then sleep "$POLL"; else sleep 10; fi
  done
}

cmd_status() {
  load_conf
  read_state
  pid="$(cat "$PID_FILE" 2>/dev/null | tr -d '\r\n ')"
  alive=否
  case "$pid" in
    ''|*[!0-9]*) ;;
    *) kill -0 "$pid" 2>/dev/null && alive=是 ;;
  esac
  cap="$(read_capacity 2>/dev/null)"
  echo "battery_aware: enabled=$ENABLED cap=${cap:-未知}% low=$LOW% restore=$RESTORE% target=$TARGET applied=${s_applied:-无} prev=${s_prev:-无} hold=$s_hold watcher_pid=${pid:-无} alive=$alive"
}

case "${1:-watch}" in
  watch) watch_loop ;;
  tick) tick ;;
  status) cmd_status ;;
  *)
    echo "用法: battery_aware.sh [watch|tick|status]" >&2
    exit 2
    ;;
esac
