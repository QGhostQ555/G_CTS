#!/system/bin/sh
# Scene / WebUI 模式切换入口；只更新共享模式状态，不操作 GPU。
SD=/sdcard/Android/MW_CpuSpeedController
MOD=/data/adb/modules/MW_CpuTurboScheduler
DESC="$MOD/vtools/desc.sh"

write_mode() {
  mkdir -p "$SD"
  requested=$1
  previous=$(tr -d '\r\n ' < "$SD/config.txt" 2>/dev/null)
  case "$previous" in
    powersave|balance|performance|fast) ;;
    *) previous=balance ;;
  esac

  if ! printf '%s\n' "$requested" > "$SD/config.txt"; then
    echo "无法写入当前模式文件：$SD/config.txt" >&2
    if printf '%s\n' "$previous" > "$SD/config.txt" 2>/dev/null &&
        [ "$(cat "$SD/config.txt" 2>/dev/null)" = "$previous" ]; then
      printf 'MODE|%s|rolled_back|%s\n' "$requested" "$previous"
    else
      printf 'MODE|%s|rollback_failed|%s\n' "$requested" "$previous"
      echo "当前模式文件写入失败，且无法恢复原档位 $previous。" >&2
    fi
    return 1
  fi
  touch "$SD/config.txt" 2>/dev/null || :
  chmod 0644 "$SD/config.txt" 2>/dev/null || :
  if [ "$(cat "$SD/config.txt" 2>/dev/null)" != "$requested" ]; then
    echo "当前模式写入后校验失败，尝试恢复原档位 $previous" >&2
    if printf '%s\n' "$previous" > "$SD/config.txt" 2>/dev/null &&
        [ "$(cat "$SD/config.txt" 2>/dev/null)" = "$previous" ]; then
      printf 'MODE|%s|rolled_back|%s\n' "$requested" "$previous"
    else
      printf 'MODE|%s|rollback_failed|%s\n' "$requested" "$previous"
      echo "无法恢复原档位 $previous，请检查 config.txt。" >&2
    fi
    return 1
  fi
  printf 'MODE|%s|written\n' "$requested"
  [ -x "$DESC" ] && (sh "$DESC" >/dev/null 2>&1 &)
  # 系统参数补全：仅当本次开机的快照已存在时触发，避免开机快照采集前改写原始值
  if [ -f "$MOD/vtools/sys_tune.sh" ] && [ -s "$SD/snapshot/sysfs.snap" ]; then
    bid="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '\r\n')"
    sbid="$(sed -n 's/^# boot_id=//p' "$SD/snapshot/sysfs.snap" 2>/dev/null | head -n1 | tr -d '\r')"
    if [ -n "$bid" ] && [ "$bid" = "$sbid" ]; then
      (sh "$MOD/vtools/sys_tune.sh" apply "$requested" >/dev/null 2>&1 &)
    fi
  fi
  return 0
}

case "$1" in
  powersave|balance|performance|fast)
    write_mode "$1"
    exit $?
    ;;
  # Scene 兼容别名：pedestal（底座/高性能）→ performance；auto（自动）→ balance；
  # igoned（Scene「保持状态」）不改档，直接返回成功
  pedestal)
    write_mode performance
    exit $?
    ;;
  auto)
    write_mode balance
    exit $?
    ;;
  igoned)
    exit 0
    ;;
  init)
    [ -s "$SD/config.txt" ] || write_mode balance
    exit $?
    ;;
  "")
    cat "$SD/config.txt" 2>/dev/null
    ;;
  *)
    if [ "$1" = standby ]; then
      echo "standby 不受支持；当前档位未更改。请使用 powersave、balance、performance 或 fast。" >&2
    else
      echo "未知模式: $1" >&2
    fi
    exit 1
    ;;
esac
