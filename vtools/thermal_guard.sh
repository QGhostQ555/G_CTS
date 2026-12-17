#!/system/bin/sh
# G_CTS 温度保护（可选，默认关闭）：温度达到阈值自动降档，回落后恢复
# 用法：thermal_guard.sh watch | tick | status
#
# 规则（$SD/thermal_guard.conf）：
# - enabled=true/false（默认 false，修改后无需重启，下一轮 tick 生效）
# - warn_temp / crit_temp / cool_temp：单位 0.1℃（430 = 43.0℃），带回差避免抖动
# - warn_mode / crit_mode：达到阈值时切到的档位（默认 balance / powersave）
# - 息屏时交给 screen_aware.sh（已是省电档），本脚本不动作
# - 用户在接管期间手动换档时尊重用户选择并退出本次接管
# - 日志：$SD/service.log，行首 [thermal] 前缀

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
if [ "$SCRIPT_DIR" = "." ]; then
  MODDIR=".."
else
  MODDIR=${SCRIPT_DIR%/vtools}
fi
SD="${GCTS_SD:-/sdcard/Android/MW_CpuSpeedController}"
SERVICE_LOG="$SD/service.log"
PID_FILE="$SD/thermal_guard.pid"
STATE_FILE="$SD/thermal_guard.state"
CONF_FILE="$SD/thermal_guard.conf"

POWERCFG="${GCTS_POWERCFG:-}"
if [ -z "$POWERCFG" ]; then
  if [ -f /data/powercfg.sh ]; then
    POWERCFG=/data/powercfg.sh
  elif [ -f "$MODDIR/vtools/powercfg.sh" ]; then
    POWERCFG="$MODDIR/vtools/powercfg.sh"
  fi
fi

log_thermal() {
  mkdir -p "$SD" 2>/dev/null
  printf '[%s] [thermal] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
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

mode_rank() {
  case "$1" in
    powersave) echo 0 ;;
    balance) echo 1 ;;
    performance) echo 2 ;;
    fast) echo 3 ;;
    *) echo 9 ;;
  esac
}

fmt_temp() {
  t="$1"
  case "$t" in ''|*[!0-9-]*) printf '%s' "$t"; return ;; esac
  if [ "$t" -lt 0 ]; then
    a=$((0 - t))
    printf -- '-%d.%d' $((a / 10)) $((a % 10))
  else
    printf '%d.%d' $((t / 10)) $((t % 10))
  fi
}

ensure_conf() {
  [ -f "$CONF_FILE" ] && return 0
  mkdir -p "$SD" 2>/dev/null
  cat > "$CONF_FILE" <<'CONF'
# G_CTS 温度保护（默认关闭，可在 WebUI 设置页开启）
# 温度单位 0.1℃：430 = 43.0℃；cool_temp 为回落恢复阈值（回差）
enabled=false
warn_temp=430
crit_temp=450
cool_temp=400
warn_mode=balance
crit_mode=powersave
poll_interval=10
CONF
}

load_conf() {
  ENABLED=0
  WARN=430; CRIT=450; COOL=400
  WARN_MODE=balance; CRIT_MODE=powersave
  POLL=10
  [ -r "$CONF_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    k="${line%%=*}"; v="${line#*=}"
    k="$(printf '%s' "$k" | tr -d ' ')"
    v="$(printf '%s' "$v" | tr -d ' ')"
    case "$k" in
      enabled)
        case "$v" in
          true|TRUE|True|1|on|ON|yes|YES) ENABLED=1 ;;
          *) ENABLED=0 ;;
        esac
        ;;
      warn_temp) case "$v" in ''|*[!0-9]*) ;; *) WARN="$v" ;; esac ;;
      crit_temp) case "$v" in ''|*[!0-9]*) ;; *) CRIT="$v" ;; esac ;;
      cool_temp) case "$v" in ''|*[!0-9]*) ;; *) COOL="$v" ;; esac ;;
      warn_mode) case "$v" in powersave|balance|performance|fast) WARN_MODE="$v" ;; esac ;;
      crit_mode) case "$v" in powersave|balance|performance|fast) CRIT_MODE="$v" ;; esac ;;
      poll_interval) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 2 ] && [ "$v" -le 120 ] && POLL="$v" ;; esac ;;
    esac
  done < "$CONF_FILE"
  # 阈值合法性兜底：cool < warn <= crit
  [ "$WARN" -le "$CRIT" ] || CRIT="$WARN"
  [ "$COOL" -lt "$WARN" ] || COOL=$((WARN - 20))
  [ "$COOL" -ge 0 ] || COOL=0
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

# 输出温度（0.1℃），读不到输出空
read_temp() {
  if [ -n "${GCTS_TEMP_OVERRIDE:-}" ]; then
    printf '%s' "$GCTS_TEMP_OVERRIDE"
    return 0
  fi
  for f in /sys/class/power_supply/battery/temp /sys/class/power_supply/bms/temp; do
    [ -r "$f" ] || continue
    v="$(tr -d '\r\n ' < "$f" 2>/dev/null)"
    case "$v" in ''|*[!0-9-]*) continue ;; esac
    [ "$v" -gt 1000 ] && v=$((v / 100))
    printf '%s' "$v"
    return 0
  done
  for z in /sys/class/thermal/thermal_zone*; do
    [ -r "$z/temp" ] && [ -r "$z/type" ] || continue
    t="$(cat "$z/type" 2>/dev/null)"
    case "$t" in *battery*|*Battery*|*BAT*) ;; *) continue ;; esac
    v="$(tr -d '\r\n ' < "$z/temp" 2>/dev/null)"
    case "$v" in ''|*[!0-9-]*) continue ;; esac
    [ "$v" -gt 1000 ] && v=$((v / 100))
    printf '%s' "$v"
    return 0
  done
  printf ''
}

read_state() {
  level=none; s_prev=""; s_mtime=0; s_applied=""
  [ -f "$STATE_FILE" ] || return 0
  state="$(cat "$STATE_FILE" 2>/dev/null | tr -d '\r\n')"
  [ -n "$state" ] || return 0
  level="${state%%|*}"; rest="${state#*|}"
  s_prev="${rest%%|*}"; rest="${rest#*|}"
  s_mtime="${rest%%|*}"; s_applied="${rest#*|}"
  case "$level" in warn|crit|hold) ;; *) level=none ;; esac
  case "$s_mtime" in ''|*[!0-9]*) s_mtime=0 ;; esac
}

write_state() {
  printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" > "$STATE_FILE.tmp" 2>/dev/null &&
    mv -f "$STATE_FILE.tmp" "$STATE_FILE" 2>/dev/null
}

restore_prev() {
  reason="$1"
  if [ -n "$s_prev" ] && [ "$s_prev" != "$cur" ]; then
    if switch_mode "$s_prev"; then
      log_thermal "$reason：$cur → 恢复 $s_prev"
    else
      log_thermal "$reason：恢复 $s_prev 失败，保持 $cur"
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
  st="$(cat "$SD/screen_state.last" 2>/dev/null | tr -d '\r\n ')"
  [ "$st" = off ] && return 0
  temp="$(read_temp)"
  case "$temp" in ''|*[!0-9-]*) return 0 ;; esac
  cur="$(current_mode)"
  [ -n "$cur" ] || return 0
  cur_mtime="$(file_mtime "$SD/config.txt")"
  case "$cur_mtime" in ''|*[!0-9]*) cur_mtime=0 ;; esac
  read_state

  # 接管期间被手动切档：尊重用户，进入 hold 状态，等温度回落到 cool_temp 再恢复监测
  if [ "$level" != none ] && [ "$level" != hold ] && [ -n "$s_mtime" ] && [ "$cur_mtime" -gt $((s_mtime + 1)) ] && [ "$cur" != "$s_applied" ]; then
    log_thermal "检测到手动切档（${s_applied:-?} → $cur），退出本次温度接管，待温度回落至 $(fmt_temp "$COOL")℃ 后恢复监测"
    write_state hold "$cur" "$cur_mtime" "$cur"
    return 0
  fi
  if [ "$level" = hold ]; then
    if [ "$temp" -le "$COOL" ]; then
      rm -f "$STATE_FILE"
      log_thermal "温度回落 $(fmt_temp "$temp")℃，重新启用温度保护"
    fi
    return 0
  fi

  if [ "$level" = none ]; then
    if [ "$temp" -ge "$CRIT" ]; then
      nl=crit; target="$CRIT_MODE"
    elif [ "$temp" -ge "$WARN" ]; then
      nl=warn; target="$WARN_MODE"
    else
      return 0
    fi
    if [ "$cur" = "$target" ]; then
      write_state "$nl" "$cur" "$cur_mtime" "$cur"
      return 0
    fi
    # 温度保护只降不升：当前档位已低于目标档位（如电量感知已切到 powersave）时只记录状态
    if [ "$(mode_rank "$target")" -ge "$(mode_rank "$cur")" ]; then
      write_state "$nl" "$cur" "$cur_mtime" "$cur"
      return 0
    fi
    if switch_mode "$target"; then
      m2="$(file_mtime "$SD/config.txt")"
      write_state "$nl" "$cur" "$m2" "$target"
      log_thermal "温度 $(fmt_temp "$temp")℃：$cur → $target（记录原档位 $cur）"
    else
      log_thermal "温度 $(fmt_temp "$temp")℃：切换 $target 失败，保持 $cur"
    fi
    return 0
  fi

  if [ "$level" = warn ]; then
    if [ "$temp" -ge "$CRIT" ]; then
      if [ "$cur" != "$CRIT_MODE" ]; then
        if [ "$(mode_rank "$CRIT_MODE")" -lt "$(mode_rank "$cur")" ]; then
          if switch_mode "$CRIT_MODE"; then
            m2="$(file_mtime "$SD/config.txt")"
            write_state crit "$s_prev" "$m2" "$CRIT_MODE"
            log_thermal "温度 $(fmt_temp "$temp")℃ 升至 crit：$cur → $CRIT_MODE"
          fi
        else
          write_state crit "$s_prev" "$cur_mtime" "$cur"
        fi
      fi
      return 0
    fi
    if [ "$temp" -le "$COOL" ]; then
      if [ "$cur" = "$s_applied" ] && [ "$cur_mtime" -le $((s_mtime + 1)) ]; then
        restore_prev "温度回落 $(fmt_temp "$temp")℃"
      else
        log_thermal "温度回落：档位已被修改（当前 $cur），不恢复 ${s_prev:-原档位}"
        rm -f "$STATE_FILE"
      fi
    fi
    return 0
  fi

  # level = crit：等待回落到 cool_temp 再恢复
  if [ "$temp" -le "$COOL" ]; then
    if [ "$cur" = "$s_applied" ] && [ "$cur_mtime" -le $((s_mtime + 1)) ]; then
      restore_prev "温度回落 $(fmt_temp "$temp")℃"
    else
      log_thermal "温度回落：档位已被修改（当前 $cur），不恢复 ${s_prev:-原档位}"
      rm -f "$STATE_FILE"
    fi
  fi
}

watch_loop() {
  mkdir -p "$SD" 2>/dev/null
  printf '%s\n' "$$" > "$PID_FILE" 2>/dev/null
  trap 'rm -f "$PID_FILE" 2>/dev/null' 0
  log_thermal "温度保护服务已启动（pid $$，默认关闭，需在 WebUI 或 thermal_guard.conf 启用）"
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
  temp="$(read_temp 2>/dev/null)"
  echo "thermal_guard: enabled=$ENABLED temp=${temp:+$(fmt_temp "$temp")℃} warn=${WARN} crit=${CRIT} cool=${COOL} level=$level prev=${s_prev:-无} watcher_pid=${pid:-无} alive=$alive"
}

case "${1:-watch}" in
  watch) watch_loop ;;
  tick) tick ;;
  status) cmd_status ;;
  *)
    echo "用法: thermal_guard.sh [watch|tick|status]" >&2
    exit 2
    ;;
esac
