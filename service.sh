#!/system/bin/sh
# 开机后作为延迟服务启动
MODDIR=${0%/*}
SD=/sdcard/Android/MW_CpuSpeedController
SERVICE_LOG="$SD/service.log"

log_service() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SERVICE_LOG"
}
rotate_log() {
  file="$1"; limit="$2"
  [ -f "$file" ] || return 0
  size="$(wc -c < "$file" 2>/dev/null | tr -d ' ')"
  case "$size" in ''|*[!0-9]*) return 0 ;; esac
  [ "$size" -gt "$limit" ] || return 0
  mv -f "$file" "$file.1" 2>/dev/null || :
}

wait_until_login() {
  while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 0.5; done
  # 用户首次解锁前无 /sdcard 读写权限
  t=/sdcard/Android/.PERMISSION_TEST_GCTS
  true > "$t"
  while [ ! -f "$t" ]; do sleep 2; true > "$t"; done
  rm -f "$t"
}
wait_until_login
mkdir -p "$SD"
rotate_log "$SERVICE_LOG" 262144
rotate_log "$SD/log.txt" 1048576
SUPERVISOR_PID="$$"
printf '%s\n' "$SUPERVISOR_PID" > "$SD/service.pid"
DPID=
restore_legacy_app_affinity() {
  records=/data/local/tmp/gcts-app-affinity.records
  boot_id="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
  legacy_pid="$(cat /data/local/tmp/gcts-app-affinity.pid 2>/dev/null)"
  case "$legacy_pid" in
    ''|*[!0-9]*) ;;
    *)
      legacy_cmd=
      [ -r "/proc/$legacy_pid/cmdline" ] &&
        legacy_cmd="$(tr '\000' ' ' < "/proc/$legacy_pid/cmdline" 2>/dev/null)"
      case "$legacy_cmd" in
        *app-affinity.sh*watch*)
          kill "$legacy_pid" 2>/dev/null
          tries=0
          while kill -0 "$legacy_pid" 2>/dev/null && [ "$tries" -lt 20 ]; do
            sleep 0.1
            tries=$((tries + 1))
          done
          if kill -0 "$legacy_pid" 2>/dev/null; then
            kill -9 "$legacy_pid" 2>/dev/null
            log_service "旧线程亲和性服务未响应退出信号，已强制停止"
          fi
          ;;
      esac
      ;;
  esac
  if [ -r "$records" ] && [ -n "$boot_id" ]; then
    while IFS='|' read -r pid tid start original state saved_boot; do
      case "$pid:$tid:$start" in
        *[!0-9:]*|'') continue ;;
      esac
      [ "$saved_boot" = "$boot_id" ] || continue
      case "$original" in
        ''|*[!0-9,-]*) continue ;;
      esac
      stat="/proc/$pid/task/$tid/stat"
      [ -r "$stat" ] || continue
      current="$(sed 's/^.*) //' "$stat" | awk '{print $20}')"
      [ "$current" = "$start" ] || continue
      taskset -pc "$original" "$tid" >/dev/null 2>&1 ||
        log_service "移除旧线程亲和性规则时恢复 TID $tid 失败"
    done < "$records"
  fi
  rm -f "$records" /data/local/tmp/gcts-app-affinity.pid \
    /data/local/tmp/gcts-app-affinity.status
  rm -f "$SD/app-affinity.conf" "$SD/app-affinity.discovered" \
    "$SD/app-affinity.log"
}
restore_legacy_app_affinity
remove_legacy_game_thread() {
  records=/data/local/tmp/gcts-game-thread.records
  boot_id="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
  game_pid="$(cat /data/local/tmp/gcts-game-thread.pid 2>/dev/null)"
  case "$game_pid" in
    ''|*[!0-9]*) ;;
    *)
      game_cmd=
      [ -r "/proc/$game_pid/cmdline" ] &&
        game_cmd="$(tr '\000' ' ' < "/proc/$game_pid/cmdline" 2>/dev/null)"
      case "$game_cmd" in
        *game-thread.sh*watch*)
          kill "$game_pid" 2>/dev/null
          tries=0
          while kill -0 "$game_pid" 2>/dev/null && [ "$tries" -lt 20 ]; do
            sleep 0.1
            tries=$((tries + 1))
          done
          if kill -0 "$game_pid" 2>/dev/null; then
            kill -9 "$game_pid" 2>/dev/null
            log_service "旧游戏线程服务未响应退出信号，已强制停止"
          fi
          ;;
      esac
      ;;
  esac
  if [ -r "$records" ] && [ -n "$boot_id" ]; then
    while IFS='|' read -r pid tid start original saved_boot state group applied; do
      case "$pid:$tid:$start" in
        *[!0-9:]*|'') continue ;;
      esac
      [ "$saved_boot" = "$boot_id" ] || continue
      case "$original" in
        ''|*[!0-9,-]*) continue ;;
      esac
      stat="/proc/$pid/task/$tid/stat"
      [ -r "$stat" ] || continue
      current="$(sed 's/^.*) //' "$stat" | awk '{print $20}')"
      [ "$current" = "$start" ] || continue
      taskset -pc "$original" "$tid" >/dev/null 2>&1 ||
        log_service "移除旧游戏线程亲和性规则时恢复 TID $tid 失败"
    done < "$records"
  fi
  rm -f "$records" /data/local/tmp/gcts-game-thread.pid \
    /data/local/tmp/gcts-game-thread.status
  rm -f "$SD/game-thread.enabled" "$SD/game-thread.rules" "$SD/game-thread.log"
}
remove_legacy_game_thread
force_config_flag_off() {
  section=$1
  key=$2
  config="$SD/config.ini"
  [ -f "$config" ] || return 0
  sed -i "/^\\[$section\\]/,/^\\[/ s/^[[:space:]]*$key[[:space:]]*=.*/$key = false/" "$config" ||
    return 1
  value=$(awk -v sec="[$section]" -v key="$key" '
    {
      clean=$0
      sub(/\r$/, "", clean)
    }
    clean == sec { inside=1; next }
    clean ~ /^\[/ { inside=0 }
    inside && clean ~ "^[[:space:]]*" key "[[:space:]]*=" {
      sub(/^[^=]*=[[:space:]]*/, "", clean)
      gsub(/["\r]/, "", clean)
      gsub(/[[:space:]]+$/, "", clean)
      print clean
      exit
    }
  ' "$config")
  [ -z "$value" ] || [ "$value" = false ]
}
force_legacy_gpu_controls_off() {
  force_config_flag_off function DisableQcomGpu &&
    force_config_flag_off Other AdjQcomBus_dcvs
}
stop_screen_watcher() {
  if [ -n "${SCREEN_PID:-}" ]; then
    kill "$SCREEN_PID" 2>/dev/null
    SCREEN_PID=
  fi
  pid="$(cat "$SD/screen_aware.pid" 2>/dev/null)"
  case "$pid" in
    ''|*[!0-9]*) ;;
    *)
      cmdline=
      [ -r "/proc/$pid/cmdline" ] &&
        cmdline="$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)"
      case "$cmdline" in
        *screen_aware.sh*)
          kill "$pid" 2>/dev/null
          tries=0
          while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 10 ]; do
            sleep 0.1
            tries=$((tries + 1))
          done
          kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
          ;;
      esac
      ;;
  esac
  rm -f "$SD/screen_aware.pid"
}
start_screen_watcher() {
  stop_screen_watcher
  if [ -f "$MODDIR/vtools/screen_aware.sh" ]; then
    sh "$MODDIR/vtools/screen_aware.sh" watch >/dev/null 2>&1 &
    SCREEN_PID=$!
    log_service "屏幕状态感知已启动（PID $SCREEN_PID）"
  fi
}
stop_aux_watcher() {
  script="$1"; pidfile="$2"
  pid="$(cat "$pidfile" 2>/dev/null)"
  case "$pid" in
    ''|*[!0-9]*) rm -f "$pidfile"; return 0 ;;
  esac
  cmdline=
  [ -r "/proc/$pid/cmdline" ] &&
    cmdline="$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)"
  case "$cmdline" in
    *"$script"*)
      kill "$pid" 2>/dev/null
      tries=0
      while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 10 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
      ;;
  esac
  rm -f "$pidfile"
}
start_aux_watcher() {
  script="$1"; label="$2"
  if [ -f "$MODDIR/vtools/$script" ]; then
    sh "$MODDIR/vtools/$script" watch >/dev/null 2>&1 &
    log_service "$label 已启动（PID $!）"
  fi
}
stop_app_watchers() {
  # 兼容旧版升级：停止已移除功能（温度保护/电量感知/帧率感知）遗留的监听进程
  stop_aux_watcher thermal_guard.sh "$SD/thermal_guard.pid"
  stop_aux_watcher battery_aware.sh "$SD/battery_aware.pid"
  stop_aux_watcher fps_aware.sh "$SD/fps_aware.pid"
  stop_aux_watcher telemetry.sh "$SD/telemetry.pid"
}
start_app_watchers() {
  stop_app_watchers
  start_aux_watcher telemetry.sh "数据采样服务"
}
restore_snapshot_on_exit() {
  [ -s "$SD/snapshot/sysfs.snap" ] || return 0
  [ -f "$MODDIR/vtools/snapshot.sh" ] || return 0
  sh "$MODDIR/vtools/snapshot.sh" restore >> "$SERVICE_LOG" 2>&1 ||
    log_service "还原接管前原始状态存在失败项，请查看上方 snapshot 记录"
}
cleanup_service() {
  stop_screen_watcher
  stop_app_watchers
  if [ -n "$DPID" ]; then
    kill "$DPID" 2>/dev/null
    wait "$DPID" 2>/dev/null
    [ "$(cat "$SD/daemon.pid" 2>/dev/null)" = "$DPID" ] && rm -f "$SD/daemon.pid"
  fi
  restore_snapshot_on_exit
  [ "$(cat "$SD/service.pid" 2>/dev/null)" = "$SUPERVISOR_PID" ] && rm -f "$SD/service.pid"
}
trap cleanup_service 0
trap 'exit 0' HUP INT TERM
rm -f "$SD/daemon.restart"
chmod 0755 "$MODDIR"/vtools/*.sh "$MODDIR/MW_CpuSpeedController"
[ -f "$MODDIR/rust/MW_CpuSpeedController" ] && chmod 0755 "$MODDIR/rust/MW_CpuSpeedController" 2>/dev/null
if ! cp -f "$MODDIR/vtools/powercfg.sh" /data/powercfg.sh; then
  log_service "无法部署 /data/powercfg.sh；停止启动以避免使用过期模式接口"
  exit 1
fi
if ! chmod 0755 /data/powercfg.sh; then
  log_service "无法设置 /data/powercfg.sh 执行权限"
  exit 1
fi
[ -f "$SD/config.txt" ] || echo balance > "$SD/config.txt"
if ! force_legacy_gpu_controls_off; then
  log_service "无法关闭预编译守护进程的旧版 GPU 控制开关；停止启动"
  exit 1
fi
current_mode=$(cat "$SD/config.txt" 2>/dev/null)
case "$current_mode" in
  powersave|balance|performance|fast)
    sh /data/powercfg.sh "$current_mode" >> "$SERVICE_LOG" 2>&1 ||
      log_service "模式状态同步失败：$current_mode"
    ;;
  *)
    log_service "检测到非法或缺失模式 '${current_mode:-<empty>}'，恢复为 balance"
    sh /data/powercfg.sh balance >> "$SERVICE_LOG" 2>&1 ||
      log_service "非法模式恢复 balance 失败"
    if [ "$(cat "$SD/config.txt" 2>/dev/null)" != "balance" ]; then
      log_service "模式文件未能恢复为 balance；停止启动守护进程"
      exit 1
    fi
    ;;
esac

# 接管前快照：必须在守护进程首次应用配置之前完成（每 boot 只取一次，见 snapshot.sh take）
if [ -f "$MODDIR/vtools/snapshot.sh" ]; then
  sh "$MODDIR/vtools/snapshot.sh" take >> "$SERVICE_LOG" 2>&1 ||
    log_service "接管前原始状态快照失败（继续启动）"
fi
# 系统参数补全（I/O 队列 / VM / WALT / 网络 / CPUIdle）必须在快照采集之后执行
if [ -f "$MODDIR/vtools/sys_tune.sh" ]; then
  sh "$MODDIR/vtools/sys_tune.sh" apply "$(cat "$SD/config.txt" 2>/dev/null)" >> "$SERVICE_LOG" 2>&1 ||
    log_service "系统参数补全应用失败（继续启动）"
fi
start_screen_watcher
start_app_watchers

restart_delay=2
while :; do
  if [ "$(cat "$SD/daemon.restart" 2>/dev/null)" = "restart" ]; then
    rm -f "$SD/daemon.restart"
    restart_delay=2
    log_service "收到 WebUI 重启请求，立即启动守护进程"
  fi

  rotate_log "$SD/log.txt" 1048576
  # 守护进程实现选择：$SD/daemon.impl = rust 且 rust 二进制存在时用 Rust 版，否则预编译版
  daemon_impl="$(tr -d '\r\n ' < "$SD/daemon.impl" 2>/dev/null)"
  DAEMON_BIN="$MODDIR/MW_CpuSpeedController"
  if [ "$daemon_impl" = "rust" ] && [ -x "$MODDIR/rust/MW_CpuSpeedController" ]; then
    DAEMON_BIN="$MODDIR/rust/MW_CpuSpeedController"
  fi
  case "$DAEMON_BIN" in
    */rust/*) "$DAEMON_BIN" >> "$SD/daemon.stderr.log" 2>&1 & ;;
    *) "$DAEMON_BIN" & ;;
  esac
  DPID=$!
  printf '%s\n' "$DPID" > "$SD/daemon.pid"
  sleep 3

  if kill -0 "$DPID" 2>/dev/null; then
    case "$DAEMON_BIN" in
      */rust/*) log_service "调度守护进程运行中（PID $DPID，实现：Rust）" ;;
      *) log_service "调度守护进程运行中（PID $DPID，实现：预编译）" ;;
    esac
    sh "$MODDIR/vtools/desc.sh"
    if [ "$(cat "$SD/daemon.restart" 2>/dev/null)" = "restart" ]; then
      rm -f "$SD/daemon.restart"
      kill "$DPID" 2>/dev/null
    fi
    wait "$DPID"
    daemon_status=$?
  else
    wait "$DPID"
    daemon_status=$?
    log_service "调度守护进程启动失败（exit $daemon_status）"
  fi

  [ "$(cat "$SD/daemon.pid" 2>/dev/null)" = "$DPID" ] && rm -f "$SD/daemon.pid"
  restart_request=$(cat "$SD/daemon.restart" 2>/dev/null)
  if [ "$restart_request" = "$DPID" ] || [ "$restart_request" = "restart" ]; then
    rm -f "$SD/daemon.restart"
    log_service "收到 WebUI 重启请求，重新启动守护进程"
    restart_delay=2
    continue
  fi

  log_service "守护进程意外退出（exit $daemon_status）；先还原接管前原始状态，再切换到 balance 后自动重试"
  restore_snapshot_on_exit
  sh /data/powercfg.sh balance >> "$SERVICE_LOG" 2>&1 ||
    log_service "异常退出后恢复 balance 失败"
  if [ "$(cat "$SD/config.txt" 2>/dev/null)" != "balance" ]; then
    log_service "模式文件未能恢复为 balance；等待后重试恢复"
  fi
  # 让屏幕感知按当前亮灭屏重新同步一次（息屏时自动回省电、亮屏时清理陈旧记录）
  rm -f "$SD/screen_state.last"
  sh "$MODDIR/vtools/desc.sh"
  log_service "${restart_delay} 秒后重试守护进程"
  waited=0
  expedite_restart=0
  while [ "$waited" -lt "$restart_delay" ]; do
    if [ "$(cat "$SD/daemon.restart" 2>/dev/null)" = "restart" ]; then
      rm -f "$SD/daemon.restart"
      expedite_restart=1
      break
    fi
    sleep 1
    waited=$((waited + 1))
  done
  if [ "$expedite_restart" -eq 1 ]; then
    restart_delay=2
    continue
  fi
  [ "$restart_delay" -lt 60 ] && restart_delay=$((restart_delay * 2))
  [ "$restart_delay" -gt 60 ] && restart_delay=60
done
