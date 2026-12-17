#!/system/bin/sh
# G_CTS 按应用自动切档：前台应用命中规则时切到指定档位，离开后恢复进入前档位
# 用法：app_mode.sh watch | tick | status
#
# 规则（$SD/app_mode.conf）：
# - enabled=true/false（默认 false，修改后无需重启，下一轮 tick 生效）
# - 每行一条：包名=档位（powersave|balance|performance|fast）
# - 支持前缀通配：com.foo.*=performance（最长前缀优先，精确匹配优先于通配）
# - 未命中规则的应用：恢复进入该应用前的档位
# - 息屏时交给 screen_aware.sh 处理，本脚本清空状态不抢档位
# - 用户在应用内手动换档（config.txt 被改动）时尊重用户选择，离开时不覆盖
# - 日志：$SD/service.log，行首 [app] 前缀

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
if [ "$SCRIPT_DIR" = "." ]; then
  MODDIR=".."
else
  MODDIR=${SCRIPT_DIR%/vtools}
fi
SD="${GCTS_SD:-/sdcard/Android/MW_CpuSpeedController}"
SERVICE_LOG="$SD/service.log"
PID_FILE="$SD/app_mode.pid"
STATE_FILE="$SD/app_mode.state"
CONF_FILE="$SD/app_mode.conf"

POWERCFG="${GCTS_POWERCFG:-}"
if [ -z "$POWERCFG" ]; then
  if [ -f /data/powercfg.sh ]; then
    POWERCFG=/data/powercfg.sh
  elif [ -f "$MODDIR/vtools/powercfg.sh" ]; then
    POWERCFG="$MODDIR/vtools/powercfg.sh"
  fi
fi

log_app() {
  mkdir -p "$SD" 2>/dev/null
  printf '[%s] [app] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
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
# G_CTS 按应用自动切档（默认关闭，可在 WebUI 设置页开启）
# 每行一条规则：包名=档位（powersave / balance / performance / fast）
# 支持前缀通配：com.example.*=performance（最长前缀优先）
# 例：
# com.miHoYo.Yuanshen=performance
# com.ss.android.ugc.aweme=powersave
enabled=false
poll_interval=5
CONF
}

load_conf() {
  ENABLED=0
  POLL=5
  [ -r "$CONF_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in
      enabled=*)
        v="${line#*=}"
        case "$v" in
          true|TRUE|True|1|on|ON|yes|YES) ENABLED=1 ;;
          *) ENABLED=0 ;;
        esac
        ;;
      poll_interval=*)
        v="${line#*=}"
        case "$v" in
          ''|*[!0-9]*) ;;
          *) [ "$v" -ge 1 ] && [ "$v" -le 60 ] && POLL="$v" ;;
        esac
        ;;
    esac
  done < "$CONF_FILE"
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

# 输出当前前台包名；读不到输出空
detect_fg_pkg() {
  if [ -n "${GCTS_FG_PKG:-}" ]; then
    printf '%s' "$GCTS_FG_PKG"
    return 0
  fi
  out="$(dumpsys activity activities 2>/dev/null | grep -E 'mResumedActivity|topResumedActivity|ResumedActivity' | head -n 1)"
  pkg="$(printf '%s' "$out" | sed -n 's/.* [uU][0-9]* \([A-Za-z0-9_.]*\)\/.*/\1/p' | head -n 1)"
  if [ -z "$pkg" ]; then
    out="$(dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp' | head -n 1)"
    pkg="$(printf '%s' "$out" | sed -n 's/.* \([A-Za-z0-9_.]*\)\/[A-Za-z0-9_.$]*.*/\1/p' | head -n 1)"
  fi
  case "$pkg" in
    *[!A-Za-z0-9_.]*|'') printf '' ;;
    *) printf '%s' "$pkg" ;;
  esac
}

# 输出命中的档位（精确优先，其次最长前缀通配），未命中输出空
match_rule() {
  p="$1"
  best=""; bestlen=0; exact=""
  [ -r "$CONF_FILE" ] || { printf ''; return 0; }
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$line" in ''|*'='*) ;; *) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    k="${line%%=*}"; v="${line#*=}"
    k="$(printf '%s' "$k" | tr -d ' ')"
    v="$(printf '%s' "$v" | tr -d ' ')"
    case "$v" in powersave|balance|performance|fast) ;; *) continue ;; esac
    [ -n "$k" ] || continue
    case "$k" in
      "$p") exact="$v" ;;
      *[*])
        base="${k%'*'}"
        [ -n "$base" ] || continue
        case "$p" in
          "$base"*)
            l=${#base}
            if [ "$l" -gt "$bestlen" ]; then best="$v"; bestlen="$l"; fi
            ;;
        esac
        ;;
    esac
  done < "$CONF_FILE"
  if [ -n "$exact" ]; then printf '%s' "$exact"; else printf '%s' "$best"; fi
}

read_state() {
  s_pkg=""; s_applied=""; s_prev=""; s_mtime=""
  [ -f "$STATE_FILE" ] || return 0
  state="$(cat "$STATE_FILE" 2>/dev/null | tr -d '\r\n')"
  [ -n "$state" ] || return 0
  s_pkg="${state%%|*}"; rest="${state#*|}"
  s_applied="${rest%%|*}"; rest="${rest#*|}"
  s_prev="${rest%%|*}"; s_mtime="${rest#*|}"
  case "$s_mtime" in ''|*[!0-9]*) s_mtime=0 ;; esac
}

write_state() {
  printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" > "$STATE_FILE.tmp" 2>/dev/null &&
    mv -f "$STATE_FILE.tmp" "$STATE_FILE" 2>/dev/null
}

# 屏幕状态：复用 screen_aware 写入的 screen_state.last；缺失按亮屏处理
screen_off() {
  st="$(cat "$SD/screen_state.last" 2>/dev/null | tr -d '\r\n ')"
  [ "$st" = off ]
}

# 刚亮屏 3 秒内先让 screen_aware 完成恢复，避免互相覆盖
screen_settling() {
  [ -f "$SD/screen_state.last" ] || return 1
  lm="$(file_mtime "$SD/screen_state.last")"
  now="$(date +%s 2>/dev/null)"
  case "$lm" in ''|*[!0-9]*) return 1 ;; esac
  case "$now" in ''|*[!0-9]*) return 1 ;; esac
  [ $((now - lm)) -lt 3 ]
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
      log_app "息屏：清除应用规则状态（档位交给屏幕状态感知）"
    fi
    return 0
  fi
  screen_settling && return 0
  # 温度保护接管期间让权：保留状态但暂不切档，避免互相覆盖
  if [ -s "$SD/thermal_guard.state" ]; then
    return 0
  fi
  pkg="$(detect_fg_pkg)"
  [ -n "$pkg" ] || return 0
  rule="$(match_rule "$pkg")"
  cur="$(current_mode)"
  [ -n "$cur" ] || return 0
  cur_mtime="$(file_mtime "$SD/config.txt")"
  case "$cur_mtime" in ''|*[!0-9]*) cur_mtime=0 ;; esac
  read_state
  if [ -n "$rule" ]; then
    if [ "$pkg" = "$s_pkg" ]; then
      # 同一应用：档位不再是我们写入的，视为用户手动切档；仍等于我们写入的则只刷新 mtime
      if [ -n "$s_applied" ] && [ "$cur" != "$s_applied" ]; then
        write_state "$pkg" "$cur" "$cur" "$cur_mtime"
        log_app "检测到手动切档（${s_applied:-?} → $cur），应用规则暂不覆盖 $pkg"
      elif [ "$cur_mtime" -ne "$s_mtime" ]; then
        write_state "$pkg" "$s_applied" "$s_prev" "$cur_mtime"
      fi
      return 0
    fi
    # 切换应用或首次命中：记录进入前的档位（若上一状态仍由规则生效，沿用其原档位）
    prev="$cur"
    if [ -n "$s_applied" ] && [ "$cur" = "$s_applied" ] && [ -n "$s_prev" ]; then
      prev="$s_prev"
    fi
    if [ "$cur" = "$rule" ]; then
      write_state "$pkg" "$rule" "$prev" "$cur_mtime"
      return 0
    fi
    if switch_mode "$rule"; then
      m2="$(file_mtime "$SD/config.txt")"
      write_state "$pkg" "$rule" "$prev" "$m2"
      log_app "应用切换：$pkg → $rule（进入前档位 $prev）"
    else
      log_app "应用切换：$pkg → $rule 失败，保持 $cur"
    fi
    return 0
  fi
  # 未命中规则：离开规则应用时恢复
  [ -n "$s_pkg" ] || return 0
  if [ -n "$s_applied" ] && [ "$cur" = "$s_applied" ]; then
    if [ -n "$s_prev" ] && [ "$s_prev" != "$cur" ]; then
      if switch_mode "$s_prev"; then
        log_app "离开应用：$s_pkg → 恢复 $s_prev"
      else
        log_app "离开应用：$s_pkg → 恢复 $s_prev 失败，保持 $cur"
      fi
    fi
  else
    log_app "离开应用：$s_pkg 档位已被手动修改（当前 $cur），不恢复"
  fi
  rm -f "$STATE_FILE"
}

watch_loop() {
  mkdir -p "$SD" 2>/dev/null
  printf '%s\n' "$$" > "$PID_FILE" 2>/dev/null
  trap 'rm -f "$PID_FILE" 2>/dev/null' 0
  log_app "按应用自动切档服务已启动（pid $$，默认关闭，需在 WebUI 或 app_mode.conf 启用）"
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
  fg="$(detect_fg_pkg 2>/dev/null)"
  echo "app_mode: enabled=$ENABLED poll=${POLL}s fg=${fg:-未知} state_pkg=${s_pkg:-无} applied=${s_applied:-无} prev=${s_prev:-无} watcher_pid=${pid:-无} alive=$alive"
}

case "${1:-watch}" in
  watch) watch_loop ;;
  tick) tick ;;
  status) cmd_status ;;
  *)
    echo "用法: app_mode.sh [watch|tick|status]" >&2
    exit 2
    ;;
esac
