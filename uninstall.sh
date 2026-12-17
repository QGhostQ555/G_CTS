#!/system/bin/sh
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
SD=/sdcard/Android/MW_CpuSpeedController
GPU_RESTORE_FAILED=0
SNAPSHOT_RESTORE_FAILED=0
POWERCFG=/data/powercfg.sh
if [ ! -f "$POWERCFG" ] || ! grep -q "restore_gpu" "$POWERCFG" 2>/dev/null; then
  if [ -f "$MODDIR/vtools/legacy_gpu_restore.sh" ]; then
    POWERCFG="$MODDIR/vtools/legacy_gpu_restore.sh"
  elif [ -f "$MODDIR/vtools/powercfg.sh" ]; then
    POWERCFG="$MODDIR/vtools/powercfg.sh"
  fi
fi

stop_pidfile() {
  pidfile=$1
  pattern=$2
  pid="$(cat "$pidfile" 2>/dev/null)"
  case "$pid" in ''|*[!0-9]*) return 0 ;; esac
  kill -0 "$pid" 2>/dev/null || return 0
  cmdline=
  [ -r "/proc/$pid/cmdline" ] &&
    cmdline="$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)"
  case "$cmdline" in
    *"$pattern"*)
      kill "$pid" 2>/dev/null
      tries=0
      while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 20 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
      ;;
  esac
}

# 先停开机服务看护与各监听服务，避免它们继续拉起守护进程或改写档位
stop_pidfile "$SD/app_mode.pid" "app_mode.sh"
stop_pidfile "$SD/thermal_guard.pid" "thermal_guard.sh"
stop_pidfile "$SD/battery_aware.pid" "battery_aware.sh"
stop_pidfile "$SD/fps_aware.pid" "fps_aware.sh"
stop_pidfile "$SD/telemetry.pid" "telemetry.sh"
stop_pidfile "$SD/screen_aware.pid" "screen_aware.sh"
stop_pidfile "$SD/service.pid" "service.sh"
killall -9 MW_CpuSpeedController 2>/dev/null

# 卸载前还原接管前保存的原始 sysfs 状态（若本次安装/启动留下过快照）
if [ -s "$SD/snapshot/sysfs.snap" ]; then
  if [ -f "$MODDIR/vtools/snapshot.sh" ]; then
    result=$(sh "$MODDIR/vtools/snapshot.sh" restore 2>&1)
    status=$?
    [ -n "$result" ] && echo "$result"
    if [ "$status" -ne 0 ]; then
      SNAPSHOT_RESTORE_FAILED=1
      echo "警告：部分原始 sysfs 状态未能还原；快照将保留在 $SD/snapshot 供手动处理。"
    fi
  else
    SNAPSHOT_RESTORE_FAILED=1
    echo "警告：发现接管前快照但找不到还原脚本；快照将保留在 $SD/snapshot。"
  fi
fi

if [ -s "$SD/gpu_idle_timer.orig" ] || [ -s "$SD/gpu_freq.orig" ]; then
  if [ ! -f "$POWERCFG" ]; then
    GPU_RESTORE_FAILED=1
    echo "警告：发现旧版 GPU 原值记录，但找不到兼容恢复脚本；记录将保留。"
  else
    if [ -s "$SD/gpu_idle_timer.orig" ]; then
      result=$(sh "$POWERCFG" restore_gpu 2>&1)
      status=$?
      [ -n "$result" ] && echo "$result"
      if [ "$status" -eq 0 ]; then
        rm -f "$SD/gpu_idle_timer.orig" "$SD/gpu_idle_timer.unsupported"
      else
        GPU_RESTORE_FAILED=1
        echo "警告：旧版 GPU idle_timer 未能恢复；原值记录将保留。"
      fi
    fi
    if [ -s "$SD/gpu_freq.orig" ]; then
      result=$(sh "$POWERCFG" restore_gpu_freq 2>&1)
      status=$?
      [ -n "$result" ] && echo "$result"
      if [ "$status" -ne 0 ]; then
        GPU_RESTORE_FAILED=1
        echo "警告：旧版 GPU 频率范围未能恢复；原值记录将保留。"
      fi
    fi
  fi
fi

rm -rf /data/powercfg.sh /data/powercfg.json /data/powercfg
if [ "$GPU_RESTORE_FAILED" -eq 1 ] || [ "$SNAPSHOT_RESTORE_FAILED" -eq 1 ]; then
  [ "$GPU_RESTORE_FAILED" -eq 1 ] && echo "保留 $SD 中的旧版 GPU 原值记录，供手动恢复。"
  [ "$SNAPSHOT_RESTORE_FAILED" -eq 1 ] && echo "保留 $SD/snapshot 中的原始状态快照，供手动恢复。"
else
  rm -rf "$SD"
fi
pm uninstall io.github.xsheeee.cs_controller >/dev/null 2>&1
echo "G_CTS 已卸载，请重启手机"
