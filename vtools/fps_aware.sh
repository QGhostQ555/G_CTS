#!/system/bin/sh
# G_CTS 帧率感知（FAS-lite）：采样前台图层帧间隔，连续掉帧时临时抬高前台 uclamp.min，回落后恢复
# 用法：fps_aware.sh watch | tick | status
#
# 规则（$SD/fps_aware.conf）：
# - enabled=true/false（默认 false，修改后无需重启，下一轮 tick 生效）
# - poll_interval=3（秒）
# - jank_enter=0.15 / jank_exit=0.08（掉帧比例进入/退出阈值，带迟滞）
# - boost_uclamp=60（掉帧时写入 /dev/cpuctl/top-app/cpu.uclamp.min 的下限提升值，0-100）
# - min_frames=30（单次采样最少有效帧数，太少不判定）
# 采样方式：dumpsys SurfaceFlinger --list 找前台图层 → --latency <layer> 取帧时间戳，
# 计算 fps 与掉帧比例（帧间隔 > 1.5×刷新周期记为掉帧）。不切换档位，只临时抬 uclamp.min。
# 日志：$SD/service.log，行首 [fps] 前缀

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
if [ "$SCRIPT_DIR" = "." ]; then
  MODDIR=".."
else
  MODDIR=${SCRIPT_DIR%/vtools}
fi
SD="${GCTS_SD:-/sdcard/Android/MW_CpuSpeedController}"
SERVICE_LOG="$SD/service.log"
PID_FILE="$SD/fps_aware.pid"
STATE_FILE="$SD/fps_aware.state"
CONF_FILE="$SD/fps_aware.conf"
UCLAMP_FILE="${GCTS_UCLAMP_FILE:-/dev/cpuctl/top-app/cpu.uclamp.min}"

log_fps() {
  mkdir -p "$SD" 2>/dev/null
  printf '[%s] [fps] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
}

ensure_conf() {
  [ -f "$CONF_FILE" ] && return 0
  mkdir -p "$SD" 2>/dev/null
  cat > "$CONF_FILE" <<'CONF'
# G_CTS 帧率感知（FAS-lite，默认关闭，可在 WebUI 设置页开启）
# 采样前台图层帧间隔，连续掉帧时临时抬高前台 uclamp.min，回落后恢复；不切换档位
enabled=false
poll_interval=3
jank_enter=0.15
jank_exit=0.08
boost_uclamp=60
min_frames=30
CONF
}

load_conf() {
  ENABLED=0
  POLL=3; JANK_ENTER=15; JANK_EXIT=8; BOOST=60; MIN_FRAMES=30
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
      poll_interval) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 1 ] && [ "$v" -le 30 ] && POLL="$v" ;; esac ;;
      jank_enter) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 1 ] && [ "$v" -le 100 ] && JANK_ENTER="$v" ;; esac ;;
      jank_exit) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 0 ] && [ "$v" -le 100 ] && JANK_EXIT="$v" ;; esac ;;
      boost_uclamp) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 1 ] && [ "$v" -le 100 ] && BOOST="$v" ;; esac ;;
      min_frames) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 8 ] && [ "$v" -le 120 ] && MIN_FRAMES="$v" ;; esac ;;
    esac
  done < "$CONF_FILE"
  [ "$JANK_EXIT" -le "$JANK_ENTER" ] || JANK_EXIT=$((JANK_ENTER / 2))
}

file_mtime() {
  stat -c %Y "$1" 2>/dev/null || date +%s 2>/dev/null
}

screen_off() {
  st="$(cat "$SD/screen_state.last" 2>/dev/null | tr -d '\r\n ')"
  [ "$st" = off ]
}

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

detect_layer() {
  pkg="$1"
  if [ -n "${GCTS_LAYER_OVERRIDE:-}" ]; then
    printf '%s' "$GCTS_LAYER_OVERRIDE"
    return 0
  fi
  [ -n "$pkg" ] || { printf ''; return 0; }
  dumpsys SurfaceFlinger --list 2>/dev/null | grep -F "$pkg" |
    grep -vE 'Background for|NavigationBar|StatusBar|InputMethod|Wallpaper' | tail -n 1
}

# 输出 "fps jank_ratio frames"；无效采样返回 1
sample_frames() {
  if [ -n "${GCTS_FPS_OVERRIDE:-}" ]; then
    printf '%s\n' "$GCTS_FPS_OVERRIDE"
    return 0
  fi
  layer="$1"
  [ -n "$layer" ] || return 1
  out="$(dumpsys SurfaceFlinger --latency "$layer" 2>/dev/null | awk '
    NR==1 { refresh=$1+0; next }
    {
      a=$2+0
      if (a<=0 || a>=9000000000000000000) next
      if (first==0) first=a
      if (prev>0) {
        dt=a-prev
        if (dt>0) {
          tot+=dt; cnt++
          if (refresh>0 && dt > refresh*1.5) jank++
        }
      }
      prev=a; n++
    }
    END {
      if (n<8 || cnt<1 || first<=0 || prev<=first) exit 1
      fps=(n-1)*1000000000.0/(prev-first)
      printf "%.1f %.3f %d\n", fps, jank/cnt, n
    }')"
  [ -n "$out" ] || return 1
  printf '%s\n' "$out"
}

read_state() {
  boosting=0; bad=0; good=0; saved=""; last_fps=""; last_ratio=""
  [ -f "$STATE_FILE" ] || return 0
  state="$(cat "$STATE_FILE" 2>/dev/null | tr -d '\r\n')"
  [ -n "$state" ] || return 0
  IFS='|' read -r s_boost s_bad s_good s_saved s_fps s_ratio <<EOF
$state
EOF
  case "$s_boost" in 1|0) boosting="$s_boost" ;; esac
  case "$s_bad" in ''|*[!0-9]*) s_bad=0 ;; esac
  case "$s_good" in ''|*[!0-9]*) s_good=0 ;; esac
  bad="$s_bad"; good="$s_good"; saved="$s_saved"; last_fps="$s_fps"; last_ratio="$s_ratio"
}

write_state() {
  printf '%s|%s|%s|%s|%s|%s\n' "$boosting" "$bad" "$good" "$saved" "$last_fps" "$last_ratio" > "$STATE_FILE.tmp" 2>/dev/null &&
    mv -f "$STATE_FILE.tmp" "$STATE_FILE" 2>/dev/null
}

read_uclamp() {
  v="$(tr -d '\r\n ' < "$UCLAMP_FILE" 2>/dev/null)"
  case "$v" in ''|*[!0-9]*) printf '' ;; *) printf '%s' "$v" ;; esac
}

write_uclamp() {
  printf '%s' "$1" > "$UCLAMP_FILE" 2>/dev/null
}

restore_uclamp() {
  cur_u="$(read_uclamp)"
  if [ -n "$saved" ] && [ -n "$cur_u" ] && [ "$cur_u" = "$BOOST" ] && [ "$cur_u" != "$saved" ]; then
    if write_uclamp "$saved"; then
      log_fps "恢复前台 uclamp.min $BOOST → $saved"
    fi
  fi
  boosting=0; bad=0; good=0; saved=""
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
  read_state
  if [ "$ENABLED" -ne 1 ]; then
    if [ "$boosting" -eq 1 ]; then restore_uclamp; fi
    [ -f "$STATE_FILE" ] && rm -f "$STATE_FILE"
    return 0
  fi
  if screen_off; then
    if [ "$boosting" -eq 1 ]; then restore_uclamp; fi
    [ -f "$STATE_FILE" ] && rm -f "$STATE_FILE"
    return 0
  fi
  pkg="$(detect_fg_pkg)"
  layer="$(detect_layer "$pkg")"
  sample="$(sample_frames "$layer" 2>/dev/null)"
  if [ -z "$sample" ]; then
    # 无有效采样（静止画面/图层不可读）：保持现状，不改变 boost
    return 0
  fi
  set -- $sample
  fps="$1"; ratio="$2"; frames="$3"
  case "$ratio" in ''|*[!0-9.]*) return 0 ;; esac
  case "$frames" in ''|*[!0-9]*) return 0 ;; esac
  [ "$frames" -ge "$MIN_FRAMES" ] || return 0
  # 用整数比较比例阈值：ratio*1000 与 jank_enter*10 比较（jank_enter 存的是百分比×10 的整数，如 0.15→15）
  ratio_milli="$(awk -v r="$ratio" 'BEGIN{printf "%d", r*1000+0.5}')"
  enter_milli=$((JANK_ENTER * 10))
  exit_milli=$((JANK_EXIT * 10))
  last_fps="$fps"; last_ratio="$ratio"

  cur_u="$(read_uclamp)"
  if [ "$boosting" -ne 1 ]; then
    if [ "$ratio_milli" -ge "$enter_milli" ]; then
      bad=$((bad + 1))
    else
      bad=0
    fi
    good=0
    if [ "$bad" -ge 2 ]; then
      if [ -n "$cur_u" ] && [ "$cur_u" -lt "$BOOST" ]; then
        saved="$cur_u"
        if write_uclamp "$BOOST"; then
          log_fps "掉帧比例 ${ratio}（fps ${fps}）连续 $bad 次 ≥ 阈值：前台 uclamp.min $saved → $BOOST"
          boosting=1; bad=0; good=0
        else
          log_fps "掉帧比例 ${ratio}：写入 uclamp.min 失败，跳过"
          bad=0
        fi
      else
        # 当前 uclamp 已 ≥ boost，无需接管
        bad=0
      fi
    fi
    write_state
    return 0
  fi

  # boosting：若守护进程切档写入了新值（既非 boost 也非 saved），更新 saved 后重新抬高
  if [ -n "$cur_u" ] && [ "$cur_u" != "$BOOST" ] && [ "$cur_u" != "$saved" ]; then
    saved="$cur_u"
  fi
  if [ -n "$cur_u" ] && [ "$cur_u" -lt "$BOOST" ]; then
    write_uclamp "$BOOST"
  fi
  if [ "$ratio_milli" -le "$exit_milli" ]; then
    good=$((good + 1))
    bad=0
  else
    good=0
  fi
  if [ "$good" -ge 3 ]; then
    log_fps "掉帧比例回落至 ${ratio}（fps ${fps}）连续 $good 次：恢复 uclamp.min"
    restore_uclamp
    rm -f "$STATE_FILE"
    return 0
  fi
  write_state
}

watch_loop() {
  mkdir -p "$SD" 2>/dev/null
  printf '%s\n' "$$" > "$PID_FILE" 2>/dev/null
  trap 'rm -f "$PID_FILE" 2>/dev/null' 0
  log_fps "帧率感知（FAS-lite）服务已启动（pid $$，默认关闭，需在 WebUI 或 fps_aware.conf 启用）"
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
  echo "fps_aware: enabled=$ENABLED boosting=$boosting saved_uclamp=${saved:-无} last_fps=${last_fps:-无} last_jank=${last_ratio:-无} watcher_pid=${pid:-无} alive=$alive"
}

case "${1:-watch}" in
  watch) watch_loop ;;
  tick) tick ;;
  status) cmd_status ;;
  *)
    echo "用法: fps_aware.sh [watch|tick|status]" >&2
    exit 2
    ;;
esac
