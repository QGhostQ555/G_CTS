#!/system/bin/sh
# G_CTS 数据采样：周期性记录档位、各 policy 频率/上限/调速器、电量、温度、前台 uclamp 与帧率
# 用法：telemetry.sh watch | tick | sample | status | report
#
# 配置（$SD/telemetry.conf）：
# - enabled=true/false（默认 true，修改后无需重启，下一轮 tick 生效）
# - interval=60（采样间隔秒，5-3600）
# - max_kb=512（单个 CSV 超过该大小轮转为 status.csv.1）
# 输出：$SD/telemetry/status.csv（首次采样自动写表头）
# 列：time,epoch,mode,capacity,battery_temp,status,p0..p7,top_uclamp_min,top_uclamp_max,fps,jank
#     其中 pN 为 "当前频率/上限/调速器"（如 1555200/1785600/walt），节点不存在则留空
# 日志：$SD/service.log，行首 [telemetry] 前缀

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
if [ "$SCRIPT_DIR" = "." ]; then
  MODDIR=".."
else
  MODDIR=${SCRIPT_DIR%/vtools}
fi
SD="${GCTS_SD:-${SD:-/sdcard/Android/MW_CpuSpeedController}}"
SYSROOT="${SYSROOT:-/sys}"
CPUDIR="${CPUDIR:-$SYSROOT/devices/system/cpu}"
BATTERY_DIR="${BATTERY_DIR:-$SYSROOT/class/power_supply/battery}"
CPUCTL_DIR="${GCTS_CPUCTL_DIR:-/dev/cpuctl}"
SERVICE_LOG="$SD/service.log"
DATA_DIR="$SD/telemetry"
CSV_FILE="$DATA_DIR/status.csv"
PID_FILE="$SD/telemetry.pid"
CONF_FILE="$SD/telemetry.conf"

log_tm() {
  mkdir -p "$SD" 2>/dev/null
  printf '[%s] [telemetry] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
}

ensure_conf() {
  [ -f "$CONF_FILE" ] && return 0
  mkdir -p "$SD" 2>/dev/null
  cat > "$CONF_FILE" <<'CONF'
# G_CTS 数据采样：周期记录档位/频率/电量/温度/帧率，写入 $SD/telemetry/status.csv
enabled=true
interval=60
max_kb=512
CONF
}

load_conf() {
  ENABLED=1
  INTERVAL=60; MAX_KB=512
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
      interval) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 5 ] && [ "$v" -le 3600 ] && INTERVAL="$v" ;; esac ;;
      max_kb) case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 16 ] && [ "$v" -le 8192 ] && MAX_KB="$v" ;; esac ;;
    esac
  done < "$CONF_FILE"
}

read_value() {
  [ -r "$1" ] && tr -d '\r\n ' < "$1" 2>/dev/null
}

csv_quote() {
  escaped=$(printf '%s' "$1" | sed 's/"/""/g')
  printf '"%s"' "$escaped"
}

# 输出一行 CSV
sample() {
  mkdir -p "$DATA_DIR" 2>/dev/null || return 1
  if [ ! -s "$CSV_FILE" ]; then
    printf '%s\n' 'time,epoch,mode,capacity,battery_temp,status,p0,p1,p2,p3,p4,p5,p6,p7,top_uclamp_min,top_uclamp_max,fps,jank' > "$CSV_FILE" 2>/dev/null || return 1
  fi
  now="$(date '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null)"
  epoch="$(date +%s 2>/dev/null)"
  mode="$(read_value "$SD/config.txt")"
  cap="$(read_value "$BATTERY_DIR/capacity")"
  btemp="$(read_value "$BATTERY_DIR/temp")"
  bstatus="$(read_value "$BATTERY_DIR/status")"
  pol0=""; pol1=""; pol2=""; pol3=""; pol4=""; pol5=""; pol6=""; pol7=""
  for i in 0 1 2 3 4 5 6 7; do
    d="$CPUDIR/cpufreq/policy$i"
    if [ -d "$d" ]; then
      cur="$(read_value "$d/scaling_cur_freq")"
      mx="$(read_value "$d/scaling_max_freq")"
      gov="$(read_value "$d/scaling_governor")"
      val="$cur/$mx/$gov"
      eval "pol$i=\"\$val\""
    fi
  done
  umin="$(read_value "$CPUCTL_DIR/top-app/cpu.uclamp.min")"
  umax="$(read_value "$CPUCTL_DIR/top-app/cpu.uclamp.max")"
  fps=""; jank=""
  if [ -s "$SD/fps_aware.state" ]; then
    fps="$(cut -d'|' -f5 "$SD/fps_aware.state" 2>/dev/null | tr -d '\r\n ')"
    jank="$(cut -d'|' -f6 "$SD/fps_aware.state" 2>/dev/null | tr -d '\r\n ')"
  fi
  line="$(csv_quote "$now"),$(csv_quote "$epoch"),$(csv_quote "$mode"),$(csv_quote "$cap"),$(csv_quote "$btemp"),$(csv_quote "$bstatus"),$(csv_quote "$pol0"),$(csv_quote "$pol1"),$(csv_quote "$pol2"),$(csv_quote "$pol3"),$(csv_quote "$pol4"),$(csv_quote "$pol5"),$(csv_quote "$pol6"),$(csv_quote "$pol7"),$(csv_quote "$umin"),$(csv_quote "$umax"),$(csv_quote "$fps"),$(csv_quote "$jank")"
  printf '%s\n' "$line" >> "$CSV_FILE" 2>/dev/null || return 1
  # 超过上限时轮转，只保留当前与上一份
  size="$(wc -c < "$CSV_FILE" 2>/dev/null | tr -d ' ')"
  case "$size" in
    ''|*[!0-9]*) ;;
    *)
      if [ "$size" -gt $((MAX_KB * 1024)) ]; then
        mv -f "$CSV_FILE" "$CSV_FILE.1" 2>/dev/null || :
        printf '%s\n' 'time,epoch,mode,capacity,battery_temp,status,p0,p1,p2,p3,p4,p5,p6,p7,top_uclamp_min,top_uclamp_max,fps,jank' > "$CSV_FILE" 2>/dev/null || :
      fi
      ;;
  esac
  return 0
}

load_conf_cached() {
  m="$(stat -c %Y "$CONF_FILE" 2>/dev/null)"
  if [ "$CONF_LOADED" = 1 ] && [ -n "$m" ] && [ "$m" = "$CONF_MTIME" ]; then return 0; fi
  load_conf
  CONF_MTIME="$m"
  CONF_LOADED=1
}
tick() {
  ensure_conf
  load_conf_cached
  [ "$ENABLED" -eq 1 ] || return 0
  sample
}

# 按档位汇总当前与上一份 CSV
cmd_report() {
  files=""
  [ -f "$CSV_FILE" ] && files="$CSV_FILE"
  [ -f "$CSV_FILE.1" ] && files="$CSV_FILE.1 $files"
  [ -n "$files" ] || { echo "telemetry: 暂无采样数据（$CSV_FILE）"; return 0; }
  # shellcheck disable=SC2086
  cat $files 2>/dev/null | awk -F',' '
    function unq(s){ gsub(/^"|"$/, "", s); return s }
    function num(s){ s=unq(s); gsub(/[^0-9.-]/,"",s); return s+0 }
    NR==1 { next }
    {
      mode=unq($3); if (mode=="") next
      n[mode]++
      cap=num($4); temp=num($5)
      if (cap>0) { capsum[mode]+=cap; capn[mode]++ }
      if (temp!=0) {
        # 统一成 0.1℃ 刻度
        if (temp>1000) temp=temp/100
        tempsum[mode]+=temp; tempn[mode]++
        if (temp>tempmax[mode]) tempmax[mode]=temp
      }
      fps=unq($17); jank=unq($18)
      if (fps!="") { fpssum[mode]+=fps; fpsn[mode]++ }
      if (jank!="") { janksum[mode]+=jank; jankn[mode]++ }
      for (i=0;i<8;i++) {
        v=unq($(7+i)); if (v=="") continue
        split(v, a, "/")
        if (a[1]+0>0) { csum[mode,i]+=a[1]; cn[mode,i]++; if (a[2]+0>0) { mmax[mode,i]=a[2] } }
      }
    }
    END {
      if (length(n)==0) { print "telemetry: 暂无可汇总的数据"; exit }
      for (m in n) {
        printf "== 模式 %s：样本 %d", m, n[m]
        if (capn[m]>0) printf "，平均电量 %.0f%%", capsum[m]/capn[m]
        if (tempn[m]>0) printf "，平均温度 %.1f℃，最高 %.1f℃", tempsum[m]/tempn[m]/10, tempmax[m]/10
        if (fpsn[m]>0) printf "，平均FPS %.1f", fpssum[m]/fpsn[m]
        if (jankn[m]>0) printf "，平均掉帧 %.3f", janksum[m]/jankn[m]
        printf "\n"
        for (i=0;i<8;i++) {
          if (cn[m,i]>0) printf "   policy%d 平均当前 %.0f MHz（上限 %.0f MHz）\n", i, csum[m,i]/cn[m,i]/1000, mmax[m,i]/1000
        }
      }
    }'
}

cmd_status() {
  load_conf
  pid="$(cat "$PID_FILE" 2>/dev/null | tr -d '\r\n ')"
  alive=否
  case "$pid" in
    ''|*[!0-9]*) ;;
    *) kill -0 "$pid" 2>/dev/null && alive=是 ;;
  esac
  if [ -s "$CSV_FILE" ]; then
    count=$(($(wc -l < "$CSV_FILE" 2>/dev/null | tr -d ' ') - 1))
    [ "$count" -lt 0 ] && count=0
    size="$(wc -c < "$CSV_FILE" 2>/dev/null | tr -d ' ')"
    last="$(tail -n 1 "$CSV_FILE" 2>/dev/null | cut -d',' -f1 | tr -d '"')"
  else
    count=0; size=0; last=""
  fi
  echo "telemetry: enabled=$ENABLED interval=${INTERVAL}s samples=$count size=${size:-0}B last=${last:-无} watcher_pid=${pid:-无} alive=$alive"
}

watch_loop() {
  mkdir -p "$SD" 2>/dev/null
  printf '%s\n' "$$" > "$PID_FILE" 2>/dev/null
  trap 'rm -f "$PID_FILE" 2>/dev/null' 0
  log_tm "数据采样服务已启动（pid $$）"
  while :; do
    tick
    load_conf_cached
    if [ "$ENABLED" -eq 1 ]; then sleep "$INTERVAL"; else sleep 10; fi
  done
}

case "${1:-watch}" in
  watch) watch_loop ;;
  tick) tick ;;
  sample) ensure_conf; load_conf; sample ;;
  status) cmd_status ;;
  report) cmd_report ;;
  *)
    echo "用法: telemetry.sh [watch|tick|sample|status|report]" >&2
    exit 2
    ;;
esac
