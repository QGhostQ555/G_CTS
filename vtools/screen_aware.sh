#!/system/bin/sh
# G_CTS 屏幕状态感知：息屏自动切省电档，亮屏恢复息屏前档位
# 用法：screen_aware.sh watch | tick | status
#
# 规则：
# - 息屏：当前不是 powersave 时记录原档位（$SD/screen_prev_mode），再切到 powersave；
#         已经是 powersave 则清掉旧记录。
# - 亮屏：仅当当前仍是我们切出的 powersave、且 config.txt 在息屏期间未被修改过时才恢复原档位；
#         用户息屏期间手动换过档（哪怕换回 powersave）则尊重用户选择，不再恢复。
# - 通话中（skip_in_call=true，默认开）：检测到通话（telephony mCallState=2）期间忽略屏幕亮灭，
#         保持当前档位不变，避免通话中息屏/亮屏来回切档；进入通话时若已因息屏切到 powersave，
#         先恢复一次原档位；通话结束后再按当前亮灭屏重新同步。
# - 防抖（debounce_sec=2，默认 2 秒）：屏幕状态需持续稳定达到该秒数才动作，过滤短暂抖动。
# - 息屏延迟（off_delay_sec=3，默认 3 秒，0 关闭）：确认息屏后等待该秒数再切省电，防误触/瞬时息屏。
# - 跳过条件（默认开启）：充电中不切省电（skip_when_charging）；检测到音频播放跳过（skip_media）；
#   前台为导航应用跳过（skip_navigation）。仅在息屏切档时检查。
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
CALL_FILE="$SD/screen_call.active"
PENDING_FILE="$SD/screen_state.pending"
OFF_SINCE_FILE="$SD/screen_off.since"
CALL_RECHECK=3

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

now_epoch() {
  n="$(date +%s 2>/dev/null)"
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  printf '%s' "$n"
}

ensure_conf() {
  [ -f "$CONF_FILE" ] && return 0
  mkdir -p "$SD" 2>/dev/null
  printf '# G_CTS 屏幕状态感知：息屏自动切省电档，亮屏恢复原档位\n# 设为 false 可关闭此功能（修改后无需重启，1 秒内生效）\n# 通话中保持当前档位、忽略亮灭屏（默认开启）\n# 屏幕状态持续稳定 debounce_sec 秒后才切换，过滤短暂抖动\n# off_delay_sec：确认息屏后延迟切省电（防误触）；skip_*：充电/音频/导航时跳过息屏省电\nenabled=true\nskip_in_call=true\ndebounce_sec=2\noff_delay_sec=3\nskip_when_charging=true\nskip_media=true\nskip_navigation=true\n' > "$CONF_FILE" 2>/dev/null
}

load_conf() {
  ENABLED=1
  SKIP_CALL=1
  DEBOUNCE=2
  OFF_DELAY=3
  SKIP_CHARGING=1
  SKIP_MEDIA=1
  SKIP_NAV=1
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
          *[Ff][Aa][Ll][Ss][Ee]*|*[Oo][Ff][Ff]*|*0*) ENABLED=0 ;;
        esac
        ;;
      skip_in_call)
        case "$v" in
          *[Ff][Aa][Ll][Ss][Ee]*|*[Oo][Ff][Ff]*|*0*) SKIP_CALL=0 ;;
        esac
        ;;
      debounce_sec)
        case "$v" in
          ''|*[!0-9]*) ;;
          *) [ "$v" -le 10 ] && DEBOUNCE="$v" ;;
        esac
        ;;
      off_delay_sec)
        case "$v" in
          ''|*[!0-9]*) ;;
          *) [ "$v" -le 30 ] && OFF_DELAY="$v" ;;
        esac
        ;;
      skip_when_charging)
        case "$v" in
          *[Ff][Aa][Ll][Ss][Ee]*|*[Oo][Ff][Ff]*|*0*) SKIP_CHARGING=0 ;;
        esac
        ;;
      skip_media)
        case "$v" in
          *[Ff][Aa][Ll][Ss][Ee]*|*[Oo][Ff][Ff]*|*0*) SKIP_MEDIA=0 ;;
        esac
        ;;
      skip_navigation)
        case "$v" in
          *[Ff][Aa][Ll][Ss][Ee]*|*[Oo][Ff][Ff]*|*0*) SKIP_NAV=0 ;;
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

# 通话中（摘机/通话界面激活）返回 0。优先 telephony.registry 的 mCallState（2=OFFHOOK），
# 双卡取任一卡为 2 即算通话；输出里没有 mCallState 时回退检查 AudioManager 是否处于 MODE_IN_CALL。
detect_call_active() {
  if [ -n "${GCTS_CALL_STATE_OVERRIDE:-}" ]; then
    case "$GCTS_CALL_STATE_OVERRIDE" in
      call|offhook|2|1|true|on) return 0 ;;
      *) return 1 ;;
    esac
  fi
  out="$(dumpsys telephony.registry 2>/dev/null)"
  if [ -n "$out" ]; then
    vals="$(printf '%s\n' "$out" | sed -n 's/.*mCallState=\([0-9][0-9]*\).*/\1/p')"
    if [ -n "$vals" ]; then
      printf '%s\n' "$vals" | grep -qx '2' && return 0
      return 1
    fi
  fi
  if dumpsys audio 2>/dev/null | grep -q 'MODE_IN_CALL'; then
    return 0
  fi
  return 1
}

# 充电中（Charging/Full）
is_charging() {
  if [ -n "${GCTS_CHARGING_OVERRIDE:-}" ]; then
    [ "$GCTS_CHARGING_OVERRIDE" = 1 ] && return 0 || return 1
  fi
  for f in /sys/class/power_supply/battery/status /sys/class/power_supply/bms/status; do
    [ -r "$f" ] || continue
    st="$(tr -d '\r\n ' < "$f" 2>/dev/null)"
    case "$st" in Charging|charging|Full|full|CHARGING|FULL) return 0 ;; esac
  done
  return 1
}

# 检测到音频播放（AudioService 有 state:started 的播放器）
detect_media_active() {
  if [ -n "${GCTS_MEDIA_OVERRIDE:-}" ]; then
    [ "$GCTS_MEDIA_OVERRIDE" = 1 ] && return 0 || return 1
  fi
  dumpsys audio 2>/dev/null | grep -q 'state:started'
}

# 前台为常见导航应用
detect_navigation_active() {
  if [ -n "${GCTS_NAV_OVERRIDE:-}" ]; then
    [ "$GCTS_NAV_OVERRIDE" = 1 ] && return 0 || return 1
  fi
  out="$(dumpsys activity activities 2>/dev/null | grep -E 'mResumedActivity|topResumedActivity|ResumedActivity' | head -n 1)"
  case "$out" in
    *com.autonavi*|*com.baidu.BaiduMap*|*com.google.android.apps.maps*|*com.tencent.map*|*com.baidu.navi*|*navigation*|*com.waze*) return 0 ;;
  esac
  return 1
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
  if [ "$SKIP_CHARGING" -eq 1 ] && is_charging; then
    log_screen "息屏：充电中，跳过自动省电"
    return 0
  fi
  if [ "$SKIP_MEDIA" -eq 1 ] && detect_media_active; then
    log_screen "息屏：检测到音频播放，跳过自动省电"
    return 0
  fi
  if [ "$SKIP_NAV" -eq 1 ] && detect_navigation_active; then
    log_screen "息屏：前台为导航应用，跳过自动省电"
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

# 恢复 $PREV_FILE 记录的原档位；reason 为日志前缀（亮屏 / 通话中）
restore_prev_mode() {
  reason="$1"
  [ -f "$PREV_FILE" ] || return 0
  line="$(cat "$PREV_FILE" 2>/dev/null | tr -d '\r\n')"
  rm -f "$PREV_FILE"
  prev="${line%%|*}"
  saved="${line#*|}"
  [ "$saved" = "$line" ] && saved=""
  case "$prev" in
    powersave|balance|performance|fast) ;;
    *)
      log_screen "$reason：原档位记录无效（$prev），忽略"
      return 0
      ;;
  esac
  cur="$(current_mode)"
  if [ "$cur" != powersave ]; then
    log_screen "$reason：当前档位已是 ${cur:-未知}（息屏期间被手动切换），不恢复 $prev"
    return 0
  fi
  mtime="$(file_mtime "$SD/config.txt")"
  case "$mtime" in ''|*[!0-9]*) mtime=0 ;; esac
  case "$saved" in ''|*[!0-9]*) saved=0 ;; esac
  if [ "$saved" -gt 0 ] && [ "$mtime" -gt $((saved + 1)) ]; then
    log_screen "$reason：息屏期间模式文件被修改（仍为 powersave），尊重手动选择不恢复 $prev"
    return 0
  fi
  if switch_mode "$prev"; then
    log_screen "$reason：powersave → $prev（恢复原档位）"
  else
    log_screen "$reason：恢复 $prev 失败，保持 powersave"
  fi
}

handle_screen_on() {
  restore_prev_mode "亮屏"
}

tick() {
  mkdir -p "$SD" 2>/dev/null
  ensure_conf
  load_conf
  [ "$ENABLED" -eq 1 ] || return 0
  state="$(detect_screen_state)"
  last="$(cat "$LAST_FILE" 2>/dev/null | tr -d '\r\n ')"

  # 通话中：保持当前档位不变，忽略屏幕亮灭（避免通话时反复切档）
  if [ "$SKIP_CALL" -eq 1 ]; then
    in_call=0
    [ -f "$CALL_FILE" ] && in_call=1
    now="$(now_epoch)"
    due=0
    if [ "$in_call" -eq 1 ]; then
      cts="$(cut -d'|' -f2 "$CALL_FILE" 2>/dev/null | tr -d '\r\n ')"
      case "$cts" in ''|*[!0-9]*) cts=0 ;; esac
      if [ "$now" -eq 0 ] || [ $((now - cts)) -ge "$CALL_RECHECK" ]; then
        due=1
      fi
    elif [ "$state" != "$last" ]; then
      due=1
    fi
    if [ "$due" -eq 1 ]; then
      if detect_call_active; then
        if [ "$in_call" -eq 0 ]; then
          restore_prev_mode "通话中"
          log_screen "检测到通话：通话期间保持当前档位，忽略屏幕亮灭"
          in_call=1
        fi
        printf '1|%s\n' "$now" > "$CALL_FILE" 2>/dev/null
        if [ "$state" != "$last" ]; then
          printf '%s\n' "$state" > "$LAST_FILE" 2>/dev/null
        fi
        rm -f "$PENDING_FILE" "$OFF_SINCE_FILE"
        return 0
      elif [ "$in_call" -eq 1 ]; then
        rm -f "$CALL_FILE" "$LAST_FILE" "$PENDING_FILE"
        log_screen "通话结束：重新按当前屏幕状态同步"
        in_call=0
        last=""
      fi
    elif [ "$in_call" -eq 1 ]; then
      if [ "$state" != "$last" ]; then
        printf '%s\n' "$state" > "$LAST_FILE" 2>/dev/null
      fi
      rm -f "$PENDING_FILE"
      return 0
    fi
  fi

  if [ "$state" = "$last" ]; then
    rm -f "$PENDING_FILE"
    [ "$state" = on ] && rm -f "$OFF_SINCE_FILE"
    return 0
  fi

  # 防抖：新状态需持续 debounce_sec 秒才生效
  if [ "$DEBOUNCE" -gt 0 ]; then
    now="$(now_epoch)"
    pend="$(cat "$PENDING_FILE" 2>/dev/null | tr -d '\r\n ')"
    pstate="${pend%%|*}"
    ptime="${pend#*|}"
    [ "$pstate" = "$pend" ] && ptime=""
    case "$ptime" in ''|*[!0-9]*) ptime=0 ;; esac
    if [ "$pstate" != "$state" ]; then
      printf '%s|%s\n' "$state" "$now" > "$PENDING_FILE" 2>/dev/null
      return 0
    fi
    if [ "$now" -ne 0 ] && [ "$ptime" -gt 0 ] && [ $((now - ptime)) -lt "$DEBOUNCE" ]; then
      return 0
    fi
    rm -f "$PENDING_FILE"
  fi

  # 息屏延迟：确认息屏后需持续 off_delay_sec 秒才切省电；期间亮屏则取消
  if [ "$state" = off ]; then
    if [ "$OFF_DELAY" -gt 0 ]; then
      now="$(now_epoch)"
      since="$(cat "$OFF_SINCE_FILE" 2>/dev/null | tr -d '\r\n ')"
      case "$since" in ''|*[!0-9]*) since=0 ;; esac
      if [ "$since" -eq 0 ]; then
        printf '%s\n' "$now" > "$OFF_SINCE_FILE" 2>/dev/null
        return 0
      fi
      if [ "$now" -ne 0 ] && [ "$now" -ge "$since" ] && [ $((now - since)) -lt "$OFF_DELAY" ]; then
        return 0
      fi
      rm -f "$OFF_SINCE_FILE"
    fi
  else
    rm -f "$OFF_SINCE_FILE"
  fi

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
  in_call=否
  [ -f "$CALL_FILE" ] && in_call=是
  echo "screen_aware: enabled=$ENABLED skip_in_call=$SKIP_CALL debounce=${DEBOUNCE}s off_delay=${OFF_DELAY}s skip_charging=$SKIP_CHARGING skip_media=$SKIP_MEDIA skip_nav=$SKIP_NAV in_call=$in_call last_state=${state:-未知} prev_mode=${prev:-无} watcher_pid=${pid:-无} alive=$alive"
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
