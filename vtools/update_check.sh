#!/system/bin/sh
# G_CTS 更新检测：读取 update.json 并与本机 module.prop 比较 versionCode
# 用法：update_check.sh [check|url]
# 输出（单行，供 WebUI / 脚本解析）：
#   OK|当前版本|versionCode
#   NEW|最新版本|versionCode|zipUrl|changelog|homepage
#   ERR|失败原因
# 说明：KernelSU / Magisk 管理器可直接依据 module.prop 中的 updateJson 检测更新，
#       本脚本用于 WebUI 手动/自动检查，不依赖管理器。

SCRIPT_DIR=${0%/*}
[ "$SCRIPT_DIR" = "$0" ] && SCRIPT_DIR=.
case "$SCRIPT_DIR" in
  .|vtools) MODDIR="." ;;
  *)
    MODDIR=${SCRIPT_DIR%/vtools}
    [ -n "$MODDIR" ] || MODDIR="."
    ;;
esac
PROP="$MODDIR/module.prop"
URL_DEFAULT="https://raw.githubusercontent.com/QGhostQ555/G_CTS/main/update.json"
URL="${GCTS_UPDATE_URL:-$URL_DEFAULT}"

get_prop() {
  sed -n "s/^$1=//p" "$PROP" 2>/dev/null | tr -d '\r' | head -n 1
}

fetch_json() {
  if [ -n "${GCTS_UPDATE_FILE:-}" ] && [ -r "$GCTS_UPDATE_FILE" ]; then
    cat "$GCTS_UPDATE_FILE" 2>/dev/null
    return 0
  fi
  if command -v curl >/dev/null 2>&1; then
    out="$(curl -fsSL --max-time 8 "$URL" 2>/dev/null)" && [ -n "$out" ] && { printf '%s' "$out"; return 0; }
  fi
  if command -v wget >/dev/null 2>&1; then
    out="$(wget -q -T 8 -O - "$URL" 2>/dev/null)" && [ -n "$out" ] && { printf '%s' "$out"; return 0; }
  fi
  for bb in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /data/adb/ap/bin/busybox; do
    [ -x "$bb" ] || continue
    out="$("$bb" wget -q -T 8 -O - "$URL" 2>/dev/null)" && [ -n "$out" ] && { printf '%s' "$out"; return 0; }
  done
  return 1
}

jstr() {
  printf '%s' "$JSON" | tr -d '\n\r' |
    sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1
}

jnum() {
  printf '%s' "$JSON" | tr -d '\n\r' |
    sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" | head -n 1
}

CUR_VER="$(get_prop version)"
CUR_CODE="$(get_prop versionCode)"
case "$CUR_CODE" in ''|*[!0-9]*) echo "ERR|本机 module.prop 缺少有效 versionCode"; exit 1 ;; esac

JSON="$(fetch_json)" || { echo "ERR|无法获取 update.json（网络不可用或地址不可达）"; exit 1; }
JSON="$(printf '%s' "$JSON" | tr -d '\n\r')"

LATEST_VER="$(jstr version)"
LATEST_CODE="$(jnum versionCode)"
ZIP_URL="$(jstr zipUrl)"
CHANGELOG="$(jstr changelog)"
HOMEPAGE="$(jstr homepage)"
case "$LATEST_CODE" in ''|*[!0-9]*) echo "ERR|update.json 缺少有效 versionCode"; exit 1 ;; esac

if [ "${1:-check}" = url ]; then
  if [ -n "$ZIP_URL" ]; then printf '%s\n' "$ZIP_URL"; else printf '%s\n' "${CHANGELOG:-$HOMEPAGE}"; fi
  exit 0
fi

if [ "$LATEST_CODE" -gt "$CUR_CODE" ]; then
  echo "NEW|${LATEST_VER:-未知}|$LATEST_CODE|$ZIP_URL|$CHANGELOG|$HOMEPAGE"
  exit 0
fi
echo "OK|${CUR_VER:-未知}|$CUR_CODE"
exit 0
