#!/system/bin/sh
# G_CTS 安装脚本  ·  Ghost 基于 MoWei CpuTurboScheduler 二改
# 注：KSU / Magisk / APatch 安装器会 source 本文件，MODPATH 由安装器提供

SD=/sdcard/Android/MW_CpuSpeedController
CPUDIR=/sys/devices/system/cpu
# 与 get_config_name() 的实际映射保持一致，供安装提示使用
SUPPORTED_LIST="SDM660 SDM750G SDM765G SDM7G2+ SDM7G3 SDM7G3+ SDM7sG2 SDM855 SDM865 SDM870 SDM888 SDM8Elite SDM8G1 SDM8G1+ SDM8G2 SDM8G3 MTK720 MTK1080 MTKG99 MTK1100 MTK1200 MTK8100 MTK8200 MTK8300 MTK8300Ultra MTK8400Ultra MTK9000 MTK9200 MTK9200+ MTK9300+ MTK9400+"
MODES="powersave balance performance fast"

if ! command -v ui_print >/dev/null 2>&1; then
  ui_print() { echo "$1"; }
fi
if ! command -v abort >/dev/null 2>&1; then
  abort() { ui_print "$1"; exit 1; }
fi
say() { ui_print "$1"; }
sec() { say " "; say "▌ $1"; }

hr()  { say "──────────────────────────────"; }

# ───────────── 工具函数 ─────────────
prop() { getprop "$1"; }
num()  { v=$(cat "$1" 2>/dev/null); echo "${v:-0}"; }
get_maxfreq() { num "$CPUDIR/cpu$1/cpufreq/cpuinfo_max_freq"; }
get_socname() { cat /sys/devices/soc0/machine 2>/dev/null | tr '[A-Z]' '[a-z]'; }
soc_model()   { prop ro.soc.model; }
ghz() { v=$(($1 + 5000)); printf '%d.%02d' $((v / 1000000)) $(((v % 1000000) / 10000)); }   # kHz -> GHz(四舍五入到两位)

ini_get() {   # ini_get 文件 段 键
  sed -n "/^\[$2\]/,/^\[/p" "$1" | tr -d '\r' | sed -n "s/^$3[[:space:]]*=[[:space:]]*//p" | head -n1 | tr -d '"' | sed 's/[[:space:]]*$//'
}
ini_set() {   # ini_set 文件 段 键 新值   (仅替换数值/单词，保留行尾 CRLF 与引号)
  sed -i "/^\[$2\]/,/^\[/ s/^\($3[[:space:]]*=[[:space:]]*\)[^[:cntrl:]]*/\1$4/" "$1"
}
ini_ensure_false() {
  file=$1 section=$2 key=$3
  ini_set "$file" "$section" "$key" false || return 1
  [ "$(ini_get "$file" "$section" "$key")" = false ] && return 0
  tmp="${file}.tmp.$$"
  awk -v sec="[$section]" -v line="$key = false" '
    { clean=$0; sub(/\r$/, "", clean); print }
    clean == sec { print line }
  ' "$file" > "$tmp" && mv -f "$tmp" "$file"
}
io_scheduler_options() { # 输出一个 I/O 队列支持的调度器列表，剥除当前项方括号
  for g in $(cat "$1" 2>/dev/null); do
    g=${g#\[}; g=${g%\]}
    [ -n "$g" ] && printf '%s ' "$g"
  done
}
snap_freq() { # snap_freq policy 目标kHz → 吸附到目标以下最近 OPP；低于最低 OPP 时取最低频点
  tbl=$(cat "$CPUDIR/cpufreq/policy$1/scaling_available_frequencies" 2>/dev/null)
  [ -z "$tbl" ] && { echo "$2"; return; }
  best=0; low=999999999
  for f in $tbl; do
    [ "$f" -le "$2" ] && [ "$f" -gt "$best" ] && best=$f
    [ "$f" -lt "$low" ] && low=$f
  done
  [ "$best" -eq 0 ] && best=$low
  echo "$best"
}
policy_maxfreq() {
  hw=$(num "$CPUDIR/cpufreq/policy$1/cpuinfo_max_freq")
  case "$hw" in ''|*[!0-9]*|0) ;; *) echo "$hw"; return ;; esac
  tbl=$(cat "$CPUDIR/cpufreq/policy$1/scaling_available_frequencies" 2>/dev/null)
  max=0
  for f in $tbl; do
    case "$f" in ''|*[!0-9]*) continue ;; esac
    [ "$f" -gt "$max" ] && max=$f
  done
  echo "$max"
}
cpus_of() { # policy → "0-2"
  l=$(cat "$CPUDIR/cpufreq/policy$1/related_cpus" 2>/dev/null)
  set -- $l; [ -z "$1" ] && return
  first=$1; last=$1; for c in "$@"; do last=$c; done
  [ "$first" = "$last" ] && echo "$first" || echo "$first-$last"
}

# ───────────── SoC 识别 ─────────────
_type_lahaina()   { [ "$(get_maxfreq 7)" -gt 2600000 ] && echo SDM888; }
_type_taro() {
  [ "$(get_maxfreq 7)" -le 2918400 ] && { echo "SDM7G2+"; return; }
  case "$(get_socname)" in
    cape|capep|ukee|ukeep) echo "SDM8G1+" ;;
    waipio|waipiop)        echo "SDM8G1" ;;
  esac
}
_type_kalama()    { echo SDM8G2; }                                  # kalama 仅有 SM8550 / SM8550-AB
_type_pineapple() {
  case "$(soc_model)" in
    SM8650*) echo SDM8G3; return ;;
    SM7675*|SM8635*) echo "SDM7G3+"; return ;;
    SM7550*) echo SDM7G3; return ;;
  esac
  [ "$(get_maxfreq 7)" -le 3000000 ] && echo "SDM7G3+" || echo SDM8G3
}
_type_kona()      { [ "$(get_maxfreq 7)" -lt 3187000 ] && echo SDM865 || echo SDM870; }
_type_mt6893()    { [ "$(get_maxfreq 7)" -le 2600000 ] && echo MTK1100 || echo MTK1200; }
_type_mt6895()    { [ "$(get_maxfreq 7)" -lt 3100000 ] && echo MTK8100 || echo MTK8200; }
_type_mt6985()    { [ "$(get_maxfreq 7)" -le 3100000 ] && echo MTK9200 || echo "MTK9200+"; }

get_config_name() {
  case "$1" in
    pineapple) _type_pineapple ;;  kalama) _type_kalama ;;  taro) _type_taro ;;
    lahaina) _type_lahaina ;;      kona) _type_kona ;;      sun) echo SDM8Elite ;;
    SAIPAN) echo SDM765G ;;        sdm660|sdm636) echo SDM660 ;;
    SM7675) echo "SDM7G3+" ;;      SM7550*|crow) echo SDM7G3 ;;  msmnile) echo SDM855 ;;  parrot) echo "SDM7G2+" ;;
    bengal) echo SDM7sG2 ;;        SM7225) echo SDM750G ;;
    mt6853) echo MTK720 ;;  mt6893) _type_mt6893 ;;  mt6895) _type_mt6895 ;;
    mt6983) echo MTK9000 ;; mt6985) _type_mt6985 ;; mt6989) echo "MTK9300+" ;;
    mt6892) echo MTK8300 ;; mt6897) echo MTK8300Ultra ;; mt6899) echo MTK8400Ultra ;;
    k6991v1_64) echo "MTK9400+" ;; mt6877) echo MTK1080 ;; mt6789) echo MTKG99 ;;
    *) echo unsupported ;;
  esac
}

mode_cn() { case "$1" in powersave) echo 省电;; balance) echo 均衡;; performance) echo 性能;; fast) echo 极速;; esac; }

# ───────────── 安装流程 ─────────────
[ "$(id -u)" != "0" ] && { say "请以 root 权限安装"; exit 1; }

killall -9 MW_CpuSpeedController 2>/dev/null
if [ -s "$SD/gpu_idle_timer.orig" ] || [ -s "$SD/gpu_freq.orig" ]; then
  legacy_restorer=
  if [ -f /data/powercfg.sh ] && grep -q "restore_gpu" /data/powercfg.sh 2>/dev/null; then
    legacy_restorer=/data/powercfg.sh
  elif [ -f "$MODPATH/vtools/legacy_gpu_restore.sh" ]; then
    legacy_restorer="$MODPATH/vtools/legacy_gpu_restore.sh"
  fi
  if [ -s "$SD/gpu_idle_timer.orig" ]; then
    if [ -n "$legacy_restorer" ]; then
      legacy_result=$(sh "$legacy_restorer" restore_gpu 2>&1)
      legacy_status=$?
      [ -n "$legacy_result" ] && say "  旧版 GPU 空闲计时器恢复：$legacy_result"
      if [ "$legacy_status" -eq 0 ]; then
        rm -f "$SD/gpu_idle_timer.orig" "$SD/gpu_idle_timer.unsupported"
      else
        say "  ! 旧版 GPU 空闲计时器未能恢复，原值记录改名 .orphaned 保留后继续安装"
        mv -f "$SD/gpu_idle_timer.orig" "$SD/gpu_idle_timer.orig.orphaned" 2>/dev/null
        rm -f "$SD/gpu_idle_timer.unsupported"
      fi
    else
      say "  ! 发现旧版 GPU 空闲计时器原值记录，但没有可用的恢复脚本；记录改名 .orphaned 后继续安装"
      mv -f "$SD/gpu_idle_timer.orig" "$SD/gpu_idle_timer.orig.orphaned" 2>/dev/null
    fi
  fi
  if [ -s "$SD/gpu_freq.orig" ]; then
    if [ -n "$legacy_restorer" ]; then
      legacy_result=$(sh "$legacy_restorer" restore_gpu_freq 2>&1)
      legacy_status=$?
      [ -n "$legacy_result" ] && say "  旧版 GPU 频率范围恢复：$legacy_result"
      if [ "$legacy_status" -eq 0 ]; then
        rm -f "$SD/gpu_freq.orig"
      else
        say "  ! 旧版 GPU 频率范围未能恢复，原值记录改名 .orphaned 保留后继续安装"
        mv -f "$SD/gpu_freq.orig" "$SD/gpu_freq.orig.orphaned" 2>/dev/null
      fi
    else
      say "  ! 发现旧版 GPU 频率原值记录，但没有可用的恢复脚本；记录改名 .orphaned 后继续安装"
      mv -f "$SD/gpu_freq.orig" "$SD/gpu_freq.orig.orphaned" 2>/dev/null
    fi
  fi
fi

banner() {
  hr
  say "G_CTS $(grep_ver) · Ghost"
  say "四档调度 / 按 SoC 拓扑与真机 OPP 校准 / 系统参数补全"
  say "模式切换：Scene 接管 · 守护进程：Rust 版"
  hr
}
grep_ver() { sed -n 's/^version=//p' "$MODPATH/module.prop" | head -n1; }



device_info() {
  dev=$(prop ro.product.marketname); [ -z "$dev" ] && dev=$(prop ro.product.model)
  say "  设备型号   $dev"
  say "  芯片平台   $(soc_model)"
  say "  系统版本   Android $(prop ro.build.version.release) · 内核 $(uname -r 2>/dev/null)"
}


banner
device_info

target="$(prop ro.board.platform)"; cfgname="$(get_config_name "$target")"
if [ "$cfgname" = "unsupported" ] || [ -z "$cfgname" ]; then
  target="$(prop ro.product.board)"; cfgname="$(get_config_name "$target")"
fi
if [ "$cfgname" = "unsupported" ] || [ -z "$cfgname" ] || [ ! -f "$MODPATH/conf/$cfgname.ini" ]; then
  sec "识别失败"
  say "  处理器 [$target] 暂不支持，已中止安装（未改动系统文件）。"
  say "  当前支持的配置代号（共 31 个）："
  say "  $SUPPORTED_LIST"
  abort "! 不支持的处理器：$target"
fi

SRC="$MODPATH/conf/$cfgname.ini"
cpu_name="$(ini_get "$SRC" meta name)"

sec "处理器识别"
say "  配置名称   $cpu_name"
say "  配置代号   $cfgname"
say "  校准方式   按本机 CPUFreq policy / OPP / 调速器自动校准"
say "  频率说明   档位值为允许上限（GHz），不代表 CPU 会持续运行在该频率"

sec "部署配置"
mkdir -p "$SD"
# 升级时归档旧版 service.log，避免旧版功能（GPU/线程亲和等）遗留日志混入新版本排查
if [ -s "$SD/service.log" ]; then
  mv -f "$SD/service.log" "$SD/service.log.old" 2>/dev/null || :
fi
rm -f "$SD/Performance.conf" "$SD/Performance.conf.bak"
# 备份旧配置（保留最近 3 份，与 WebUI 备份列表兼容）
if [ -f "$SD/config.ini" ]; then
  bk="$SD/config.ini.bak.$(date +%Y%m%d-%H%M%S)"
  cp -f "$SD/config.ini" "$bk" 2>/dev/null || :
  ls -1t "$SD"/config.ini.bak.* 2>/dev/null | tail -n +4 | while IFS= read -r old_bak; do
    rm -f "$old_bak"
  done
fi
if [ -f "$SD/config.ini" ] && [ -s "$SD/config.ini" ]; then
  # 升级配置合并：保留旧配置中仍存在的键值，新模板新增键自动补齐，已移除键（如不存在的 BigCore）丢弃
  if awk '
    function trim(x){ sub(/^[ \t]+/,"",x); sub(/[ \t]+$/,"",x); return x }
    FNR==NR {
      line=$0; sub(/\r$/,"",line); t=trim(line);
      if (t ~ /^\[/) { sec=t; gsub(/^\[|\].*$/,"",sec); next }
      if (t=="" || t ~ /^[#;]/) next
      p=index(t,"="); if (!p) next
      k=trim(substr(t,1,p-1)); v=trim(substr(t,p+1));
      if (k!="") oldv[sec SUBSEP k]=v;
      next
    }
    {
      line=$0; cr=""; if (sub(/\r$/,"",line)) cr="\r";
      t=trim(line);
      if (t ~ /^\[/) { sec=t; gsub(/^\[|\].*$/,"",sec); print line cr; next }
      if (t=="" || t ~ /^[#;]/) { print line cr; next }
      p=index(t,"="); if (!p) { print line cr; next }
      k=trim(substr(t,1,p-1));
      if ((sec SUBSEP k) in oldv) print substr(line,1,index(line,"=")) " " oldv[sec SUBSEP k] cr;
      else print line cr;
    }
  ' "$SD/config.ini" "$SRC" > "$SD/config.ini.merge" 2>/dev/null && [ -s "$SD/config.ini.merge" ]; then
    mv -f "$SD/config.ini.merge" "$SD/config.ini"
    say "  已合并旧配置：保留用户调校值，补齐新版本新增键"
  else
    rm -f "$SD/config.ini.merge"
    cp -f "$SRC" "$SD/config.ini"
    say "  已复制 $cpu_name 的四档配置到 $SD/config.ini"
  fi
else
  cp -f "$SRC" "$SD/config.ini"
  say "  已复制 $cpu_name 的四档配置到 $SD/config.ini"
fi
echo "$cfgname" > "$MODPATH/profile"
ini_ensure_false "$SD/config.ini" function DisableQcomGpu ||
  abort "! 无法将旧版 GPU Boost 开关固定为关闭"
ini_ensure_false "$SD/config.ini" Other AdjQcomBus_dcvs ||
  abort "! 无法将旧版 GPU 总线开关固定为关闭"
say "  旧配置已备份为 config.ini.bak.*（保留最近 3 份）"

sec "本机能力检测"
io_common=""; io_seen=0; io_queues=0; io_sched_ok=1; io_tune_ok=1; io_tuned=0
for queue in /sys/block/*/queue; do
  [ -d "$queue" ] || continue
  io_queues=$((io_queues + 1))
  q="$queue/scheduler"
  if [ ! -r "$q" ] || [ ! -w "$q" ]; then
    io_sched_ok=0
  else
    available="$(io_scheduler_options "$q")"
    [ -n "$available" ] || io_sched_ok=0
    if [ "$io_seen" -eq 0 ]; then
      io_common="$available"; io_seen=1
    else
      common_next=""
      for g in $io_common; do
        case " $available " in *" $g "*) common_next="$common_next $g" ;; esac
      done
      io_common="${common_next# }"
    fi
  fi
  if [ -r "$queue/iostats" ] && [ -w "$queue/iostats" ] &&
     [ -r "$queue/nomerges" ] && [ -w "$queue/nomerges" ]; then
    io_tuned=$((io_tuned + 1))
  else io_tune_ok=0
  fi
done
if [ "$io_queues" -eq 0 ] || [ "$io_sched_ok" -ne 1 ] || [ "$io_seen" -eq 0 ] || [ -z "$io_common" ]; then
  ini_set "$SD/config.ini" function AdjIOScheduler false
  io_summary="I/O scheduler：未全量支持/可写 · 开关关闭"
else
  io_pick=""
  # 现代 UFS + blk-mq 设备优先 none（无调度器开销，合并由 nomerges 控制）；
  # 旧内核无 none 时依次回退 noop / mq-deadline / kyber / bfq / deadline / cfq
  for preferred in none noop mq-deadline kyber bfq deadline cfq; do
    case " $io_common " in *" $preferred "*) io_pick=$preferred; break ;; esac
  done
  [ -n "$io_pick" ] || io_pick=${io_common%% *}
  ini_set "$SD/config.ini" IO_Settings Scheduler "\"$io_pick\""
  io_summary="I/O scheduler：$io_queues 队列 · 自动 $io_pick"
fi
if [ "$io_queues" -eq 0 ] || [ "$io_sched_ok" -ne 1 ] || [ "$io_seen" -eq 0 ] || [ -z "$io_common" ] || [ "$io_tune_ok" -ne 1 ]; then
  ini_set "$SD/config.ini" IO_Settings IO_optimization false
  io_tune_summary="I/O 队列调优：scheduler 或 iostats/nomerges 未全量支持 · 开关关闭"
else
  io_tune_summary="I/O 队列调优：$io_tuned/$io_queues 队列节点可读写"
fi
idle_file="$CPUDIR/cpuidle/current_governor"
idle_available="$(cat "$CPUDIR/cpuidle/available_governors" 2>/dev/null)"
idle_current="$(cat "$idle_file" 2>/dev/null)"
idle_config="$(ini_get "$SD/config.ini" CpuIdle current_governor)"
idle_pick=""
# 首选配置值（骁龙 qcom-cpu-lpm / 联发科 menu）；不可用时按候选表回退，
# 内核文档：menu 为 tickless 默认，TEO 为定时器事件导向的备选（常更准）
for cand in "$idle_config" qcom-cpu-lpm menu teo; do
  [ -n "$cand" ] || continue
  case " $idle_available " in
    *" $cand "*) idle_pick=$cand; break ;;
  esac
done
if [ -z "$idle_available" ] || [ -z "$idle_current" ] || [ ! -w "$idle_file" ] || [ -z "$idle_pick" ]; then
  ini_set "$SD/config.ini" function CpuIdleScaling_Governor false
  idle_summary="CPUIdle：无可写接口/配置值不支持 · 开关关闭"
else
  if [ "$idle_pick" != "$idle_config" ]; then
    ini_set "$SD/config.ini" CpuIdle current_governor "\"$idle_pick\""
  fi
  idle_summary="CPUIdle：可用项 $idle_available · 当前 $idle_current · 目标 $idle_pick"
fi
say "  · 存储 I/O   $io_summary"
say "  · 队列优化   $io_tune_summary"
say "  · CPUIdle    $idle_summary"

# 校验 CoreFramework：本机不存在的 policy 从配置中移除，避免「大核无频率」幽灵簇
# （部分 8Gen2 / OEM 内核不单独暴露 policy5，A710 可能并入其他 policy）
sec "CPU 簇与 policy 校验"
say "  policy 是内核实际控制的一组 CPU；同一 policy 内核心共用频率上下限。"
for nm in Small Medium Big SuperBig; do
  p="$(ini_get "$SD/config.ini" CoreFramework ${nm}CorePath)"
  [ -z "$p" ] && continue
  if [ ! -d "$CPUDIR/cpufreq/policy$p" ]; then
    say "  ! ${nm}CorePath=policy$p 本机不存在，已从配置移除"
    # 删除该键行（保留段头）
    sed -i "/^\[CoreFramework\]/,/^\[/ {/^${nm}CorePath[[:space:]]*=/d;}" "$SD/config.ini"
    for m in $MODES; do
      sed -i "/^\[$m\]/,/^\[/ {
        /^${nm}CoreMaxFreq[[:space:]]*=/d
        /^${nm}CoreMinFreq[[:space:]]*=/d
      }" "$SD/config.ini"
    done
  else
    say "  OK  ${nm} → policy$p  cpu$(cpus_of "$p")"
  fi
done

sec "CPU 频率校准"
say "  各档上限吸附到本机 OPP；极速档使用最高可用频点，不锁最低频。"
changed=0
for nm in Small Medium Big SuperBig; do
  p="$(ini_get "$SD/config.ini" CoreFramework ${nm}CorePath)"; [ -z "$p" ] && continue
  policy_dir="$CPUDIR/cpufreq/policy$p"
  cpus="$(cpus_of "$p")"
  opp="$(cat "$policy_dir/scaling_available_frequencies" 2>/dev/null)"
  opp_count=0; opp_low=0; opp_high=0
  for f in $opp; do
    case "$f" in ''|*[!0-9]*) continue ;; esac
    opp_count=$((opp_count + 1))
    if [ "$opp_low" -eq 0 ] || [ "$f" -lt "$opp_low" ]; then opp_low=$f; fi
    [ "$f" -gt "$opp_high" ] && opp_high=$f
  done
  fast_target="$(ini_get "$SD/config.ini" fast ${nm}CoreMaxFreq)"
  hw="$(policy_maxfreq "$p")"
  fast_known=1
  if [ "$hw" -gt 0 ] 2>/dev/null; then
    fast_target=$hw
  else
    fast_known=0
  fi
  fast_max=0
  for m in $MODES; do
    cur="$(ini_get "$SD/config.ini" $m ${nm}CoreMaxFreq)"; [ -z "$cur" ] && continue
    target=$cur
    [ "$m" = fast ] && target=$fast_target
    new="$(snap_freq "$p" "$target")"
    [ "$m" = fast ] && fast_max=$new
    if [ "$new" != "$cur" ]; then
      ini_set "$SD/config.ini" "$m" "${nm}CoreMaxFreq" "$new"; changed=$((changed + 1))
    fi
  done
  if [ "$opp_count" -gt 0 ]; then
    opp_summary="$opp_count OPP $(ghz "$opp_low")–$(ghz "$opp_high") GHz"
  elif [ "$fast_known" = 1 ]; then
    opp_summary="OPP 列表不可读"
  else
    opp_summary="最高频不可读"
  fi
  mode_line="    上限："
  for m in $MODES; do
    configured="$(ini_get "$SD/config.ini" "$m" ${nm}CoreMaxFreq)"
    [ -n "$configured" ] || continue
    case "$configured" in ''|*[!0-9]*) shown="$configured" ;; *) shown="$(ghz "$configured")" ;; esac
    mode_line="$mode_line $(mode_cn "$m") $shown"
    [ "$m" = fast ] && fast_max=$configured
  done
  say "  $nm/policy$p cpu${cpus:-?} · $opp_summary ·$mode_line GHz"
done
if [ "$changed" -gt 0 ]; then
  say "  已将 $changed 项配置频率吸附到本机 OPP。"
else
  say "  配置频率未发生调整（或设备频点信息不可用）；极速档已按可读到的最高频校准。"
fi
ini_set "$SD/config.ini" fast UclampTopAppMin 100
say "  极速档前台 uclamp.min=100；全档 CPU 最低频不锁定。"
# 调速器按每个实际控制簇校验；只有所有相关 policy 都支持 schedutil 时才安全回退。
sec "调速器兼容性校验"
for m in $MODES; do
  g="$(ini_get "$SD/config.ini" "$m" scaling_governor)"
  unavailable=0; schedutil_ok=1
  for nm in Small Medium Big SuperBig; do
    p="$(ini_get "$SD/config.ini" CoreFramework ${nm}CorePath)"; [ -n "$p" ] || continue
    [ -d "$CPUDIR/cpufreq/policy$p" ] || continue
    avail="$(cat "$CPUDIR/cpufreq/policy$p/scaling_available_governors" 2>/dev/null)"
    if [ -z "$avail" ]; then schedutil_ok=0; continue; fi
    case " $avail " in *" $g "*) ;; *) unavailable=1 ;; esac
    case " $avail " in *" schedutil "*) ;; *) schedutil_ok=0 ;; esac
  done
  if [ "$unavailable" = 1 ] && [ "$schedutil_ok" = 1 ]; then
    ini_set "$SD/config.ini" "$m" scaling_governor schedutil
    say "  ! $(mode_cn "$m") 调速器 $g 在部分 policy 不可用，已回退 schedutil"
  elif [ "$unavailable" = 1 ]; then
    say "  ! $(mode_cn "$m") 调速器 $g 不可用，且 schedutil 并非所有 policy 都支持；请检查内核可用调速器列表，该档保留原配置"
  else
    say "  OK  $(mode_cn "$m") 调速器：$g"
  fi
done

cp -f "$SD/config.ini" "$MODPATH/config.default.ini"
     # WebUI「恢复出厂」使用

# 模式状态、Scene 接口
sec "接口与状态"
killall -9 MW_CpuSpeedController 2>/dev/null
cur="$(cat "$SD/config.txt" 2>/dev/null)"
case "$cur" in powersave|balance|performance|fast) ;; *) echo balance > "$SD/config.txt"; cur=balance ;; esac
sh "$MODPATH/vtools/init_vtools.sh" "$MODPATH/module.prop"
say "  当前模式   $(mode_cn "$cur")（Scene 接管切换，WebUI 只读显示与调校）"
say "  Scene 接口 已部署 /data/powercfg.sh 与 /data/powercfg.json"
say "  守护进程   Rust 版（MW_CpuSpeedController-rs，已内置配置校验/状态 JSON）"
say "  温控策略   保留厂商温控；不锁 CPU 最低频率、不改 GPU"

sec "附加功能默认状态"
say "  · 屏幕状态感知   开启   息屏延迟 3 秒切省电 / 亮屏恢复 / 通话保持 / 充电·音频·导航跳过"
say "  · 数据采样       开启   每 60 秒记录档位/频率/电量/温度到 telemetry/status.csv"
say "  · 系统参数补全   开启   I/O 队列 / VM（按 RAM）/ WALT / 网络 / CPUIdle（按档位）"
say "  · 以上均可在 WebUI → 设置 → 附加功能 中开关，修改后切档或重启生效"
sh "$MODPATH/vtools/desc.sh" "$MODPATH/module.prop" 2>/dev/null

rm -rf "$MODPATH/conf"
chmod 0755 "$MODPATH"/*.sh "$MODPATH"/vtools/*.sh "$MODPATH"/rust/MW_CpuSpeedController ||
  abort "! 无法设置模块脚本与守护进程的执行权限"

say " "; hr
say "安装完成 · G_CTS $(grep_ver)"
say "  1. 请重启设备后应用本次配置"
say "  2. 首次开机会采集接管前 sysfs 快照（$SD/snapshot），异常退出/卸载自动还原"
say "  3. WebUI 可查看频率/温度/模式/采样曲线与日志；调度日志在 $SD/log.txt"
say "  4. 配置不保证延长续航，实际效果取决于模式、负载、屏幕、温度与网络"
hr
