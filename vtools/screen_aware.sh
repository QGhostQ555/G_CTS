#!/system/bin/sh
# G_CTS 屏幕状态感知：息屏自动切省电档，亮屏恢复息屏前档位
# 用法：screen_aware.sh watch | tick | status
#
# 规则：
# - 息屏：当前不是 powersave 时记录原档位（$SD/screen_prev_mode），再切到 powersave；
#         已经是 powersave 则清掉旧记录。
# - 亮屏：仅当当前仍是我们切出的 powersave、且 config.txt 在息屏期间未被修改过时才恢复原档位；
#         用户息屏期间手动换过档（哪怕换回 powersave）则尊重用户选择，不再恢复。
# - 开关：$SD/screen_aware.conf 的 enabled=true/false（缺省 true，每轮 tick 重新读取，改完 1 秒内生效）。
# - 日志：写入 $SD/service.log，行首带 [screen] 前缀。

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
if [ "$SCRIPT_DIR" = "." ]; then
  MODDIR=".."
else
  MODDIR=${SCRIPT_DIR%/vtools}
fi
SD="${GCTS_SD:-/sdcard/Android/MW_CpuSpeedController}"
SERVICE_LOG="$SD/service.log"
PID_FILE="$SD/screen_aware.pid"
LAST_FILE="$SD/screen_state.last"
PREV_FILE="$SD/screen_prev_mode"
CONF_FILE="$SD/screen_aware.conf"

POWERCFG="${GCTS_POWERCFG:-}"
if [ -z "$POWERCFG" ]; then
  if [ -f /data/powercfg.sh ]; then
    POWERCFG=/data/powercfg.sh
  elif [ -f "$MODDIR/vtools/powercfg.sh" ]; then
    POWERCFG="$MODDIR/vtools/powercfg.sh"
  fi
fi

log_screen() {
  mkdir -p "$SD" 2>/dev/null
  printf '[%s] [screen] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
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
  printf '# G_CTS 屏幕状态感知：息屏自动切省电档，亮屏恢复原档位\n# 设为 false 可关闭此功能（修改后无需重启，1 秒内生效）\nenabled=true\n' > "$CONF_FILE" 2>/dev/null
}

load_conf() {
  ENABLED=1
  [ -r "$CONF_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      enabled*=*)
        v="${line#*=}"
        case "$v" in
          *[Ff][Aa][Ll][Ss][Ee]*|*[Oo][Ff][Ff]*|*0*) ENABLED=0 ;;
        esac
        ;;
    esac
  done < "$CONF_FILE"
}

# 输出 on / off。优先 debug.tracing.screen_state（2=ON，1/3/4=OFF/DOZE）；
# 属性缺失或为 0（unknown）时回退背光节点，都读不到按亮屏处理（避免误进省电）。
detect_screen_state() {
  if [ -n "${GCTS_SCREEN_STATE_OVERRIDE:-}" ]; then
    case "$GCTS_SCREEN_STATE_OVERRIDE" in
      on|2) printf 'on'; return ;;
      off|1|3|4) printf 'off'; return ;;
    esac
  fi
  raw="$(getprop debug.tracing.screen_state 2>/dev/null | tr -d '\r\n ')"
  case "$raw" in
    2) printf 'on'; return ;;
    1|3|4) printf 'off'; return ;;
  esac
  for b in /sys/class/leds/*/brightness; do
    [ -r "$b" ] || continue
    name="${b#/sys/class/leds/}"
    name="${name%/brightness}"
    case "$name" in
      *keyboard*|*keypad*|*button*|*keys*|*charg*|*batt*|*notif*|*torch*|*flash*|*indicator*|*breath*|*rgb*) continue ;;
    esac
    case "$name" in
      *backlight*|*lcd*|*panel*|*wled*|*disp*) ;;
      *) continue ;;
    esac
    v="$(cat "$b" 2>/dev/null | tr -d '\r\n ')"
    case "$v" in ''|*[!0-9]*) continue ;; esac
    if [ "$v" -gt 0 ]; then printf 'on'; else printf 'off'; fi
    return
  done
  printf 'on'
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

handle_screen_off() {
  cur="$(current_mode)"
  if [ -z "$cur" ]; then
    log_screen "息屏：当前模式文件无效，跳过自动省电"
    return 0
  fi
  if [ "$cur" = powersave ]; then
    rm -f "$PREV_FILE"
    return 0
  fi
  if switch_mode powersave; then
    now="$(file_mtime "$SD/config.txt")"
    if printf '%s|%s\n' "$cur" "$now" > "$PREV_FILE.tmp" 2>/dev/null &&
      mv -f "$PREV_FILE.tmp" "$PREV_FILE" 2>/dev/null; then
      log_screen "息屏：$cur → powersave（已记录原档位）"
    else
      rm -f "$PREV_FILE.tmp"
      log_screen "息屏：$cur → powersave，但记录原档位失败，亮屏时将保持省电档"
    fi
  else
    log_screen "息屏：切换到 powersave 失败，保持 $cur"
  fi
}

handle_screen_on() {
  [ -f "$PREV_FILE" ] || return 0
  line="$(cat "$PREV_FILE" 2>/dev/null | tr -d '\r\n')"
  rm -f "$PREV_FILE"
  prev="${line%%|*}"
  saved="${line#*|}"
  [ "$saved" = "$line" ] && saved=""
  case "$prev" in
    powersave|balance|performance|fast) ;;
    *)
      log_screen "亮屏：原档位记录无效（$prev），忽略"
      return 0
      ;;
  esac
  cur="$(current_mode)"
  if [ "$cur" != powersave ]; then
    log_screen "亮屏：当前档位已是 ${cur:-未知}（息屏期间被手动切换），不恢复 $prev"
    return 0
  fi
  mtime="$(file_mtime "$SD/config.txt")"
  case "$mtime" in ''|*[!0-9]*) mtime=0 ;; esac
  case "$saved" in ''|*[!0-9]*) saved=0 ;; esac
  if [ "$saved" -gt 0 ] && [ "$mtime" -gt $((saved + 1)) ]; then
    log_screen "亮屏：息屏期间模式文件被修改（仍为 powersave），尊重手动选择不恢复 $prev"
    return 0
  fi
  if switch_mode "$prev"; then
    log_screen "亮屏：powersave → $prev（恢复息屏前档位）"
  else
    log_screen "亮屏：恢复 $prev 失败，保持 powersave"
  fi
}

tick() {
  mkdir -p "$SD" 2>/dev/null
  ensure_conf
  load_conf
  [ "$ENABLED" -eq 1 ] || return 0
  state="$(detect_screen_state)"
  last="$(cat "$LAST_FILE" 2>/dev/null | tr -d '\r\n ')"
  [ "$state" = "$last" ] && return 0
  printf '%s\n' "$state" > "$LAST_FILE" 2>/dev/null
  if [ "$state" = off ]; then
    handle_screen_off
  else
    handle_screen_on
  fi
}

watch_loop() {
  mkdir -p "$SD" 2>/dev/null
  printf '%s\n' "$$" > "$PID_FILE" 2>/dev/null
  trap 'rm -f "$PID_FILE" 2>/dev/null' 0
  log_screen "屏幕状态感知已启动（pid $$）"
  while :; do
    tick
    sleep 1
  done
}

cmd_status() {
  load_conf
  state="$(cat "$LAST_FILE" 2>/dev/null | tr -d '\r\n ')"
  prev="$(cat "$PREV_FILE" 2>/dev/null | tr -d '\r\n')"
  pid="$(cat "$PID_FILE" 2>/dev/null | tr -d '\r\n ')"
  alive=否
  case "$pid" in
    ''|*[!0-9]*) ;;
    *) kill -0 "$pid" 2>/dev/null && alive=是 ;;
  esac
  echo "screen_aware: enabled=$ENABLED last_state=${state:-未知} prev_mode=${prev:-无} watcher_pid=${pid:-无} alive=$alive"
}

case "${1:-watch}" in
  watch) watch_loop ;;
  tick) tick ;;
  status) cmd_status ;;
  *)
    echo "用法: screen_aware.sh [watch|tick|status]" >&2
    exit 2
    ;;
esac
