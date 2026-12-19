/* G_CTS WebUI · Material 3  —  Ghost 基于 MoWei CpuTurboScheduler 二改
   原 WebUI 作者：酷安@瓦力喀 / 酷安@机型质检员 / 酷安@Aus_tin（本版为重写） */
(() => {
'use strict';
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const MOD = '/data/adb/modules/MW_CpuTurboScheduler';
const SD = '/sdcard/Android/MW_CpuSpeedController';

/* ───────── 图标（线性，24px） ───────── */
const P = {
  cpu: '<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5" rx="1"/><path d="M9 3v3M15 3v3M9 18v3M15 18v3M3 9h3M3 15h3M18 9h3M18 15h3"/>',
  tune: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
  game: '<path d="M6 9h12a4 4 0 0 1 3.8 5.2l-.8 2.6a2 2 0 0 1-3.3.8L15 15h-6l-2.7 2.6a2 2 0 0 1-3.3-.8l-.8-2.6A4 4 0 0 1 6 9z"/><path d="M8 11v4M6 13h4M16 12h.01M18 14h.01"/>',
  doc: '<path d="M6 3h8l5 5v13H6z"/><path d="M14 3v5h5M9 13h6M9 17h6"/>',
  gear: '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
  leaf: '<path d="M5 19c0-9 5-14 14-14 0 9-5 14-14 14z"/><path d="M5 19 14 10"/>',
  balance: '<path d="M12 4v16M6 20h12M5 8h14M5 8l-2.5 6a2.5 2.5 0 0 0 5 0zM19 8l-2.5 6a2.5 2.5 0 0 0 5 0z"/>',
  gauge: '<path d="M4.5 17a8.5 8.5 0 1 1 15 0"/><path d="M12 14l4-4"/><circle cx="12" cy="14" r="1.2"/>',
  bolt: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  chev: '<path d="M6 9l6 6 6-6"/>', check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
  refresh: '<path d="M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7"/>',
  copy: '<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h9"/>',
  trash: '<path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3"/>',
  save: '<path d="M5 3h11l3 3v15H5zM8 3v5h7V3M8 21v-7h8v7"/>',
  undo: '<path d="M9 14 4 9l5-5M4 9h10a6 6 0 0 1 0 12h-3"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l5 5"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  moon: '<path d="M20 14.5A8.5 8.5 0 0 1 9.5 4 8.5 8.5 0 1 0 20 14.5z"/>',
  auto: '<circle cx="12" cy="12" r="8"/><path d="M12 4a8 8 0 0 1 0 16z" fill="currentColor"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5v.01"/>',
  down: '<path d="M12 3v12M7 10l5 5 5-5M5 21h14"/>',
  history: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5M12 7v5l3 2"/>',
  power: '<path d="M12 3v9M6.3 6.3a8 8 0 1 0 11.4 0"/>',
  warn: '<path d="M12 3 2 20h20zM12 10v5M12 17.5v.01"/>',
  battery: '<rect x="3" y="8" width="16" height="9" rx="2"/><path d="M21 11v3"/>',
  thermo: '<path d="M10 14V5a2 2 0 0 1 4 0v9a4 4 0 1 1-4 0z"/>',
  palette: '<path d="M12 3a9 9 0 1 0 0 18c1.2 0 2-.9 2-2 0-.6-.3-1-.6-1.4-.3-.4-.4-.7-.4-1.1 0-.8.7-1.5 1.5-1.5H17a4 4 0 0 0 4-4c0-4.4-4-8-9-8z"/><circle cx="7.5" cy="11" r="1"/><circle cx="10" cy="7" r="1"/><circle cx="15" cy="7" r="1"/>',
  modesync: '<path d="M7 7h6v2H9.5A4.5 4.5 0 1 0 14 13.5"/><path d="M17 17h-6v-2h3.5A4.5 4.5 0 1 0 10 10.5"/><path d="M15 5l2 2-2 2M9 19l-2-2 2-2"/>',
};
const ic = (n, c = '') => `<svg class="ic ${c}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${P[n] || ''}</svg>`;

/* ───────── 常量 ───────── */
const MODES = [
  { id: 'powersave', name: '省电', tag: '续航优先', icon: 'leaf', hue: 145 },
  { id: 'balance', name: '均衡', tag: '日常首选', icon: 'balance', hue: 215 },
  { id: 'performance', name: '性能', tag: '重载更跟手', icon: 'gauge', hue: 30 },
  { id: 'fast', name: '极速', tag: '高性能 · 高功耗', icon: 'bolt', hue: 345 },
];
const MID = Object.fromEntries(MODES.map(m => [m.id, m]));
const CL = [['Small', '小核'], ['Medium', '中核'], ['Big', '大核'], ['SuperBig', '超大核']];
const PARAM = {
  up_rate_limit_us: ['升频间隔', 'µs · 升频后最短等待时间；较小值响应更快'],
  down_rate_limit_us: ['降频间隔', 'µs · 降频后最短等待时间；较大值减少频率来回波动'],
  down_threshold: ['降频负载阈值', '% · 低于该负载阈值时允许降频'],
  freq_step: ['频率步进', '· 每次调频变化的步长，按当前 governor 定义'],
  sampling_down_factor: ['降频采样倍率', '· 按 governor 的采样策略解释'],
  sampling_rate: ['采样间隔', 'µs · 按 governor 的采样策略解释'],
  up_threshold: ['升频负载阈值', '% · 高于该负载阈值时提高频率'],
  ignore_nice_load: ['忽略 Nice 负载', '0 / 1'],
  hispeed_load: ['高速负载阈值', '% · 负载超过该值时跳到 hispeed 频率'],
  hispeed_freq: ['高速频率', 'kHz'], target_load_shift: ['目标负载移位', ''], target_load_thresh: ['目标负载阈值', ''],
  adaptive_low_freq: ['自适应低频', 'kHz'], adaptive_high_freq: ['自适应高频', 'kHz'], pl: ['预测负载', '0 / 1'],
};
const SWITCHES = [
  ['function', 'EasScheduler', 'EAS 能效调度', '调整 EAS 参数，让任务更倾向落在高能效核心'],
  ['function', 'cpuset', '核心分组 (cpuset)', '按前台/后台限定可用核心，减少后台抢占大核'],
  ['function', 'LoadBalancing', '负载均衡', '优化 CFS 负载均衡，降低跨簇迁移抖动'],
  ['function', 'AdjIOScheduler', 'I/O 调度器', '选择并应用设备支持的块队列调度器；队列调优另行设置'],
  ['function', 'LaunchBoost', '应用启动加速', '启动应用时短暂提频，冷/热启动更快'],
  ['function', 'AffintySetter', '关键线程绑核', '对系统与传感器关键线程做亲和性绑定'],
  ['function', 'CpuIdleScaling_Governor', '自定义 CPU 空闲调速器', '使用下方选择的 CPUIdle 调速器'],
];
const HUES = [[205, '蓝'], [175, '青'], [145, '绿'], [95, '黄绿'], [40, '橙'], [345, '红'], [305, '紫'], [265, '靛']];

/* ───────── 偏好与主题 ───────── */
const prefs = (() => {
  const d = { theme: 'auto', amoled: false, seed: 215, seedMode: true };
  try {
    const o = { ...d, ...JSON.parse(localStorage.getItem('gcts.prefs') || '{}') };
    if (o.seed === 'mode') { o.seedMode = true; o.seed = 215; }
    if (typeof o.seedMode !== 'boolean') o.seedMode = true;
    if (typeof o.seed !== 'number') o.seed = 215;
    return o;
  } catch { return d; }
})();
const savePrefs = () => { try { localStorage.setItem('gcts.prefs', JSON.stringify(prefs)); } catch {} };
const mq = matchMedia('(prefers-color-scheme: dark)');
function applyTheme() {
  const dark = prefs.theme === 'dark' || (prefs.theme === 'auto' && mq.matches);
  const root = document.documentElement;
  root.classList.toggle('dark', dark);
  root.classList.toggle('amoled', dark && prefs.amoled);
  const hue = prefs.seedMode ? (MID[S.mode] || MID.balance).hue : prefs.seed;
  root.style.setProperty('--h', hue);
}
mq.addEventListener?.('change', () => applyTheme());

/* ───────── 后端：KernelSU exec ───────── */
let cbN = 0;
function sh(cmd, ms = 20000) {
  return new Promise(res => {
    const name = `__g${++cbN}_${Date.now().toString(36)}`;
    const t = setTimeout(() => { delete window[name]; res({ errno: -1, stdout: '', stderr: 'timeout' }); }, ms);
    window[name] = (errno, stdout, stderr) => { clearTimeout(t); delete window[name]; res({ errno, stdout: stdout || '', stderr: stderr || '' }); };
    try { window.ksu.exec(cmd, '{}', name); } catch (e) { clearTimeout(t); delete window[name]; res({ errno: -2, stdout: '', stderr: String(e) }); }
  });
}
const b64 = s => btoa(unescape(encodeURIComponent(s)));
const shQuote = s => `'${String(s).replace(/'/g, "'\\''")}'`;
function sanitizeConfig(text) {
  const eol = String(text).includes('\r\n') ? '\r\n' : '\n';
  const lines = String(text).split(/\r?\n/).filter(line =>
    !/^\s*(?:GpuIdleTimerMs|GpuMinFreq|GpuMaxFreq)\s*=/.test(line));
  let section = '';
  for (let i = 0; i < lines.length; i++) {
    const header = lines[i].trim().match(/^\[([^\]]+)\]$/);
    if (header) { section = header[1]; continue; }
    if ((section === 'function' && /^\s*DisableQcomGpu\s*=/.test(lines[i])) ||
        (section === 'Other' && /^\s*AdjQcomBus_dcvs\s*=/.test(lines[i])))
      lines[i] = lines[i].replace(/=.*/, '= false');
  }
  const ensureFalse = (target, key) => {
    let start = -1;
    let end = lines.length;
    for (let i = 0; i < lines.length; i++) {
      const header = lines[i].trim().match(/^\[([^\]]+)\]$/);
      if (!header) continue;
      if (start >= 0) { end = i; break; }
      if (header[1] === target) start = i;
    }
    if (start < 0) {
      if (lines.length && lines[lines.length - 1] !== '') lines.push('');
      lines.push(`[${target}]`, `${key} = false`);
      return;
    }
    const keyPattern = new RegExp(`^\\s*${key}\\s*=`);
    for (let i = start + 1; i < end; i++) {
      if (keyPattern.test(lines[i])) {
        lines[i] = lines[i].replace(/=.*/, '= false');
        return;
      }
    }
    lines.splice(end, 0, `${key} = false`);
  };
  ensureFalse('function', 'DisableQcomGpu');
  ensureFalse('Other', 'AdjQcomBus_dcvs');
  return lines.join(eol);
}
const real = {
  async info() {
    const r = await sh(`S=/sys/devices/system/cpu
echo "PROP|$(getprop ro.product.marketname)|$(getprop ro.product.model)|$(getprop ro.soc.model)|$(getprop ro.board.platform)|$(getprop ro.build.version.release)|$(uname -r)"
echo "MOD|$(sed -n 's/^version=//p' ${MOD}/module.prop)|$(cat ${MOD}/profile 2>/dev/null)|$(sed -n 's/^versionCode=//p' ${MOD}/module.prop)"
for p in $S/cpufreq/policy*; do [ -d "$p" ] || continue; n=\${p##*policy}; echo "POL|$n|$(cat $p/related_cpus)|$(cat $p/cpuinfo_max_freq)|$(cat $p/scaling_available_frequencies 2>/dev/null)|$(cat $p/scaling_available_governors 2>/dev/null)"; done
IOS=""
IOS_SEEN=0
IO_QUEUES=0
IOS_WRITABLE=1
IO_TUNABLE=1
IO_TUNED=0
for queue in /sys/block/*/queue; do
  [ -d "$queue" ] || continue
  IO_QUEUES=$((IO_QUEUES + 1))
  q="$queue/scheduler"
  if [ ! -r "$q" ] || [ ! -w "$q" ]; then IOS_WRITABLE=0; fi
  if [ -r "$queue/iostats" ] && [ -w "$queue/iostats" ] &&
     [ -r "$queue/nomerges" ] && [ -w "$queue/nomerges" ]; then
    IO_TUNED=$((IO_TUNED + 1))
  else IO_TUNABLE=0
  fi
  [ -r "$q" ] || { IOS_WRITABLE=0; continue; }
  AVAILABLE=""
  for g in $(cat "$q" 2>/dev/null); do
    g=\${g#\[}; g=\${g%\]}
    [ -n "$g" ] || continue
    case " $AVAILABLE " in *" $g "*) ;; *) AVAILABLE="$AVAILABLE $g" ;; esac
  done
  AVAILABLE=\${AVAILABLE# }
  if [ "$IOS_SEEN" -eq 0 ]; then
    IOS="$AVAILABLE"; IOS_SEEN=1
  else
    COMMON=""
    for g in $IOS; do case " $AVAILABLE " in *" $g "*) COMMON="$COMMON $g" ;; esac; done
    IOS=\${COMMON# }
  fi
done
if [ "$IOS_WRITABLE" -ne 1 ]; then IOS=""; fi
echo "IOS|$IOS"
echo "IOCAP|$IO_QUEUES|$IOS_WRITABLE|$IO_TUNABLE|$IO_TUNED"
IDLE_AVAILABLE=$(cat "$S/cpuidle/available_governors" 2>/dev/null)
IDLE_NODE="$S/cpuidle/current_governor"
IDLE_CURRENT=$(cat "$IDLE_NODE" 2>/dev/null)
IDLE_WRITABLE=0
[ -n "$IDLE_AVAILABLE" ] && [ -w "$IDLE_NODE" ] && IDLE_WRITABLE=1
echo "IDLE|$IDLE_AVAILABLE|$IDLE_CURRENT|$IDLE_WRITABLE"
`);
    return r.stdout;
  },
  async live() {
    const r = await sh(`S=/sys/devices/system/cpu/cpufreq
for p in $S/policy*; do [ -d "$p" ] || continue; n=\${p##*policy}; echo "L|$n|$(cat $p/scaling_cur_freq)|$(cat $p/scaling_max_freq)|$(cat $p/scaling_governor)"; done
echo "M|$(cat ${SD}/config.txt 2>/dev/null)"
echo "B|$(cat /sys/class/power_supply/battery/capacity)|$(cat /sys/class/power_supply/battery/temp)|$(cat /sys/class/power_supply/battery/status)"
echo "D|$(pidof MW_CpuSpeedController)"
echo "SC|$(getprop debug.tracing.screen_state 2>/dev/null)|$(cut -d'|' -f1 ${SD}/screen_prev_mode 2>/dev/null)"`, 8000);
    return r.stdout;
  },
  async readConfig() { const r = await sh(`cat ${SD}/config.ini`); return r.errno === 0 && r.stdout ? r.stdout : null; },
  async writeConfig(text) {
    text = sanitizeConfig(text);
    const n = new TextEncoder().encode(text).length;
    const r = await sh(`cd ${SD} && echo '${b64(text)}' | base64 -d > config.ini.tmp && [ -s config.ini.tmp ] && cp -f config.ini config.ini.last 2>/dev/null; mv -f config.ini.tmp config.ini && echo size=$(wc -c < config.ini)`);
    return r.errno === 0 && /size=\d+/.test(r.stdout);
  },
  async readLog(src) { const f = src === 'service' ? 'service.log' : 'log.txt'; return (await sh(`tail -n 800 ${SD}/${f} 2>/dev/null`)).stdout; },
  async clearLog(src) { const f = src === 'service' ? 'service.log' : 'log.txt'; return (await sh(`: > ${SD}/${f}`)).errno === 0; },
  async backup() { const r = await sh(`n=config.ini.bak.$(date +%Y%m%d-%H%M%S); cp -f ${SD}/config.ini ${SD}/$n && echo $n`); return r.errno === 0 ? r.stdout.trim() : null; },
  async backups() { return (await sh(`ls -t ${SD} 2>/dev/null | grep -E '^config\\.ini\\.(bak\\.[0-9-]+|last)$'`)).stdout.split('\n').filter(Boolean); },
  async restore(name) {
    if (!/^config\.ini\.(bak\.[0-9-]+|last)$/.test(name)) return false;
    const r = await sh(`cat ${SD}/${name}`);
    return r.errno === 0 && !!r.stdout && await real.writeConfig(r.stdout);
  },
  async restoreDefault() { return (await sh(`cp -f ${MOD}/config.default.ini ${SD}/config.ini`)).errno === 0; },
  async restart() {
    const r = await sh(`sh ${MOD}/vtools/restart.sh`, 20000);
    const running = r.errno === 0 && (r.stdout || '').trim().split('\n').includes('running');
    return { running, error: running ? '' : (r.stderr || r.stdout || `restart.sh exit ${r.errno}`) };
  },
  async extras() {
    const r = await sh(`SD=${SD}
MOD=${MOD}
EN=1
if [ -r "$SD/screen_aware.conf" ]; then
  V=$(sed -n 's/^[[:space:]]*enabled[[:space:]]*=[[:space:]]*//p' "$SD/screen_aware.conf" | tr -d ' "\\r' | head -n1)
  case "$V" in false|FALSE|False|0|off|no) EN=0 ;; esac
fi
PID=$(cat "$SD/screen_aware.pid" 2>/dev/null)
AL=0
case "$PID" in ''|*[!0-9]*) ;; *) kill -0 "$PID" 2>/dev/null && AL=1 ;; esac
echo "SA|$EN|$AL|$(cat "$SD/screen_state.last" 2>/dev/null)|$(cut -d'|' -f1 "$SD/screen_prev_mode" 2>/dev/null)|$(cut -d'|' -f1 "$SD/screen_call.active" 2>/dev/null)"
SNAP="$SD/snapshot/sysfs.snap"
if [ -s "$SNAP" ]; then
  N=$(awk '!/^#/ && NF {n++} END {print n+0}' "$SNAP")
  T=$(sed -n 's/^# taken_at=//p' "$SNAP" | head -n1)
  B=$(sed -n 's/^# boot_id=//p' "$SNAP" | head -n1)
  echo "SNAP|1|$N|$T|$B"
else
  echo "SNAP|0|0||"
fi
ST=1
if [ -r "$SD/sys_tune.conf" ]; then
  V=$(sed -n 's/^[[:space:]]*enabled[[:space:]]*=[[:space:]]*//p' "$SD/sys_tune.conf" | tr -d ' "\\r' | head -n1)
  case "$V" in false|FALSE|False|0|off|no) ST=0 ;; esac
fi
echo "ST|$ST|$(cat "$SD/sys_tune.state" 2>/dev/null | tr -d '\\r\\n')"
PC=0
[ -f /data/powercfg.json ] && PC=1
PE=0
[ -x /data/powercfg.sh ] && PE=1
echo "PC|$PC|$(cat "$SD/config.txt" 2>/dev/null | tr -d '\\r\\n ')|$PE"
DI=$(tr -d '\\r\\n ' < "$SD/daemon.impl" 2>/dev/null)
[ "$DI" = "rust" ] || DI=prebuilt
RA=0
[ -x "$MOD/rust/MW_CpuSpeedController" ] && RA=1
echo "DI|$DI|$RA"
TM=1
if [ -r "$SD/telemetry.conf" ]; then
  V=$(sed -n 's/^[[:space:]]*enabled[[:space:]]*=[[:space:]]*//p' "$SD/telemetry.conf" | tr -d ' "\\r' | head -n1)
  case "$V" in false|FALSE|False|0|off|no) TM=0 ;; esac
fi
TMP=$(cat "$SD/telemetry.pid" 2>/dev/null)
TML=0
case "$TMP" in ''|*[!0-9]*) ;; *) kill -0 "$TMP" 2>/dev/null && TML=1 ;; esac
TCSV="$SD/telemetry/status.csv"
if [ -s "$TCSV" ]; then
  TCN=$(($(wc -l < "$TCSV" 2>/dev/null | tr -d ' ') - 1)); [ "$TCN" -lt 0 ] && TCN=0
  TSZ=$(wc -c < "$TCSV" 2>/dev/null | tr -d ' ')
  TLST=$(tail -n 1 "$TCSV" 2>/dev/null | cut -d',' -f1 | tr -d '"')
else
  TCN=0; TSZ=0; TLST=""
fi
echo "TM|$TM|$TML|$TCN|$TSZ|$TLST"`, 8000);
    return r.stdout;
  },
  async telemetryCsv() { const r = await sh(`tail -n 600 ${SD}/telemetry/status.csv 2>/dev/null`); return r.stdout || ''; },
  async defaultConfig() { const r = await sh(`cat ${MOD}/config.default.ini 2>/dev/null`); return r.stdout || ''; },
  async snapshotStatus() { const r = await sh(`sh ${MOD}/vtools/snapshot.sh status 2>&1`, 10000); return r.stdout || ''; },
  async snapshotRestore() {
    const r = await sh(`sh ${MOD}/vtools/snapshot.sh restore 2>&1`, 20000);
    return { ok: r.errno === 0, out: ((r.stdout || '') + (r.stderr || '')).trim() };
  },
  async diag() {
    const r = await sh(`SD=${SD}
MOD=${MOD}
out="$SD/diag-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out" || exit 1
cp -f "$SD/config.ini" "$out/" 2>/dev/null
cp -f "$SD/config.default.ini" "$out/" 2>/dev/null
cp -f "$MOD/module.prop" "$out/" 2>/dev/null
cp -f "$MOD/profile" "$out/" 2>/dev/null
tail -n 300 "$SD/service.log" > "$out/service.log" 2>/dev/null
tail -n 300 "$SD/log.txt" > "$out/daemon.log" 2>/dev/null
{
  echo "== mode =="; cat "$SD/config.txt" 2>/dev/null
  echo "== sys_tune =="; sh "$MOD/vtools/sys_tune.sh" status 2>&1
  echo "== snapshot =="; sh "$MOD/vtools/snapshot.sh" status 2>&1
  echo "== cpufreq =="
  for p in /sys/devices/system/cpu/cpufreq/policy*; do [ -d "$p" ] || continue; echo "\${p##*/} cur=$(cat $p/scaling_cur_freq 2>/dev/null) max=$(cat $p/scaling_max_freq 2>/dev/null) gov=$(cat $p/scaling_governor 2>/dev/null)"; done
  echo "== screen =="; getprop debug.tracing.screen_state 2>/dev/null
  echo "== telemetry =="; sh "$MOD/vtools/telemetry.sh" status 2>&1
} > "$out/sysfs.txt" 2>&1
if tar -czf "$out.tar.gz" -C "$SD" "$(basename "$out")" 2>/dev/null; then rm -rf "$out"; echo "$out.tar.gz"; else echo "$out"; fi`, 20000);
    return (r.stdout || '').trim().split('\n').pop() || '';
  },
  async schema() { const r = await sh(`cat ${MOD}/schema.tsv 2>/dev/null`); return r.stdout || ''; },
  async daemonStatus() { const r = await sh(`cat ${SD}/daemon.status 2>/dev/null`); return r.stdout || ''; },
  async exportConfig() { const r = await sh(`cd ${SD} && n=config-export-$(date +%Y%m%d-%H%M%S).ini && cp -f config.ini "$n" && echo "$n"`); return (r.stdout || '').trim(); },
  async exportLog(src) { const f = src === 'service' ? 'service.log' : 'log.txt'; const r = await sh(`cd ${SD} && n=log-export-$(date +%Y%m%d-%H%M%S).log && cp -f '${f}' "$n" 2>/dev/null && echo "$n"`); return (r.stdout || '').trim(); },
  async deleteBackup(name) { if (!/^config\.ini\.(bak\.[0-9-]+|last)$/.test(name)) return false; const r = await sh(`rm -f ${SD}/'${name}'`); return r.errno === 0; },
  async setDaemonImpl(impl) {
    const v = impl === 'rust' ? 'rust' : 'prebuilt';
    const r = await sh(`mkdir -p ${SD} && printf '%s\\n' '${v}' > ${SD}/daemon.impl`);
    return r.errno === 0;
  },
  async setSysTune(on) {
    const v = on ? 'true' : 'false';
    const r = await sh(`SD=${SD}
CONF="$SD/sys_tune.conf"
mkdir -p "$SD"
if [ ! -f "$CONF" ]; then
  printf '%s\\n' '# G_CTS 系统参数补全（默认开启）' "enabled=${v}" 'io=true' 'vm=true' 'walt=true' 'net=true' 'cpuidle=true' > "$CONF"
else
  awk -v v='${v}' 'BEGIN{d=0} /^enabled=/{print "enabled=" v; d=1; next} {print} END{if(!d) print "enabled=" v}' "$CONF" > "$CONF.tmp" && mv -f "$CONF.tmp" "$CONF"
fi`);
    return r.errno === 0;
  },
  async setScreenAware(on) {
    const text = `# G_CTS 屏幕状态感知：息屏自动切省电档，亮屏恢复原档位\n# 设为 false 可关闭此功能（修改后无需重启，1 秒内生效）\n# skip_in_call：通话中保持当前档位、忽略屏幕亮灭；debounce_sec：屏幕状态稳定多久才切换\n# off_delay_sec：确认息屏后延迟切省电（防误触）；skip_*：充电/音频/导航时跳过息屏省电\nenabled=${on ? 'true' : 'false'}\nskip_in_call=true\ndebounce_sec=2\noff_delay_sec=3\nskip_when_charging=true\nskip_media=true\nskip_navigation=true\n`;
    const r = await sh(`mkdir -p ${SD} && echo '${b64(text)}' | base64 -d > ${SD}/screen_aware.conf`);
    return r.errno === 0;
  },
  async setTelemetry(on) {
    const v = on ? 'true' : 'false';
    const r = await sh(`SD=${SD}
CONF="$SD/telemetry.conf"
mkdir -p "$SD"
if [ ! -f "$CONF" ]; then
  printf '%s\\n' '# G_CTS 数据采样：周期记录档位/频率/电量/温度，写入 $SD/telemetry/status.csv' "enabled=${v}" 'interval=60' 'max_kb=512' > "$CONF"
else
  awk -v v='${v}' 'BEGIN{d=0} /^enabled=/{print "enabled=" v; d=1; next} {print} END{if(!d) print "enabled=" v}' "$CONF" > "$CONF.tmp" && mv -f "$CONF.tmp" "$CONF"
fi`);
    return r.errno === 0;
  },
};


let api = real;

/* ───────── INI 模型：就地改值，保留引号/空格/行尾 ───────── */
class Ini {
  constructor(text) {
    this.eol = text.includes('\r\n') ? '\r\n' : '\n';
    this.lines = text.replace(/\r\n/g, '\n').split('\n');
    this.tail = this.lines[this.lines.length - 1] === '';
    if (this.tail) this.lines.pop();
    this.map = {}; this.order = []; this.secs = [];
    let sec = null;
    this.lines.forEach((ln, i) => {
      const ms = ln.match(/^\s*\[([^\]]+)\]\s*$/);
      if (ms) { sec = ms[1].trim(); this.secs.push(sec); return; }
      const m = sec && ln.match(/^(\s*([^=\s][^=]*?)\s*=\s*)(.*?)\s*$/);
      if (!m) return;
      const raw = m[3], quoted = /^".*"$/.test(raw), v = quoted ? raw.slice(1, -1) : raw;
      const id = sec + '/' + m[2];
      this.map[id] = { i, sec, key: m[2], left: m[1], quoted, v, o: v };
      this.order.push(id);
    });
  }
  has(s, k) { return (s + '/' + k) in this.map; }
  get(s, k, d = '') { const e = this.map[s + '/' + k]; return e ? e.v : d; }
  set(s, k, v) { const e = this.map[s + '/' + k]; if (e) e.v = String(v); }
  keys(s) { return this.order.filter(id => this.map[id].sec === s).map(id => this.map[id].key); }
  changes() { return this.order.filter(id => this.map[id].v !== this.map[id].o).map(id => this.map[id]); }
  mod(s, k) { const e = this.map[s + '/' + k]; return !!e && e.v !== e.o; }
  commit() { this.order.forEach(id => { this.map[id].o = this.map[id].v; }); }
  toString() {
    const out = this.lines.slice();
    this.order.forEach(id => { const e = this.map[id]; out[e.i] = e.left + (e.quoted ? `"${e.v}"` : e.v); });
    return out.join(this.eol) + (this.tail ? this.eol : '');
  }
}

/* ───────── 全局状态 ───────── */
const S = {
  info: null, ini: null, mode: 'balance', running: false, demo: false, ready: false, error: null,
  page: 'home', tab: 'mode', edit: 'balance', live: null, busy: false, saving: false,
  logs: null, logLv: 'ALL', logQ: '', logSrc: 'daemon', open: { freq: true },
  extras: null, chartMetric: 'temp', chartRange: 'all', chartRows: [], logAuto: false, logMod: 'ALL', dstatus: null,
  clusters: [], profile: '', soc: null,
};

/* ───────── 数据解析 ───────── */
const fmtG = k => (k / 1e6).toFixed(2);
const rangeStr = a => { if (!a.length) return ''; const s = [...a].sort((x, y) => x - y), o = []; let i = 0;
  while (i < s.length) { let j = i; while (j + 1 < s.length && s[j + 1] === s[j] + 1) j++; o.push(j > i ? `${s[i]}-${s[j]}` : `${s[i]}`); i = j + 1; } return o.join(','); };
const parseCpus = t => { const o = []; String(t).split(',').forEach(p => { const m = p.trim().match(/^(\d+)(?:-(\d+))?$/); if (m) for (let i = +m[1]; i <= +(m[2] ?? m[1]); i++) o.push(i); }); return o; };

function parseInfo(t) {
  const o = {
    prop: {}, mod: {}, pol: {}, ios: [], idle: [],
    ioc: { queues: 0, scheduler: false, tuning: false, tuned: 0 },
    idleWritable: false,
  };
  t.split('\n').forEach(ln => {
    const f = ln.replace(/\r/g, '').split('|');
    if (f[0] === 'PROP') o.prop = { dev: f[1] || f[2], soc: f[3], plat: f[4], and: f[5], kern: f[6] };
    else if (f[0] === 'MOD') o.mod = { ver: f[1], profile: (f[2] || '').trim(), code: (f[3] || '').trim() };
    else if (f[0] === 'POL') o.pol[+f[1]] = { cpus: (f[2] || '').trim().split(/\s+/).filter(Boolean).map(Number), max: +f[3] || 0,
      freqs: (f[4] || '').trim().split(/\s+/).filter(Boolean).map(Number).sort((a, b) => a - b), govs: (f[5] || '').trim().split(/\s+/).filter(Boolean) };
    else if (f[0] === 'IOS') o.ios = (f[1] || '').replace(/[\[\]]/g, '').trim().split(/\s+/).filter(Boolean);
    else if (f[0] === 'IOCAP') o.ioc = { queues: +f[1] || 0, scheduler: f[2] === '1', tuning: f[3] === '1', tuned: +f[4] || 0 };
    else if (f[0] === 'IDLE') {
      o.idle = (f[1] || '').trim().split(/\s+/).filter(Boolean);
      o.idleCurrent = (f[2] || '').trim();
      o.idleWritable = f[3] === '1';
    }
  });
  if (!o.ioc.scheduler) o.ios = [];
  if (!o.idleWritable) o.idle = [];
  return o;
}
function buildContext() {
  const ini = S.ini, info = S.info;
  const name = ini.get('meta', 'name');
  let prof = info.mod.profile;
  if (!window.SOC_DATA[prof]) prof = Object.keys(window.SOC_DATA).find(k => window.SOC_DATA[k].name === name) || '';
  S.profile = prof; S.soc = window.SOC_DATA[prof] || null;
  S.clusters = [];
  const usedPol = new Set();
  // 只挂载本机真实存在的 cpufreq policy，避免 8Gen2 等机型缺少 policy5 时画出「大核 上限 -」
  CL.forEach(([key, nm]) => {
    if (!ini.has('CoreFramework', key + 'CorePath')) return;
    let p = +ini.get('CoreFramework', key + 'CorePath');
    if (!info.pol[p]) {
      const si = CL.findIndex(([k]) => k === key);
      const alt = S.soc?.paths?.[si];
      if (alt != null && info.pol[+alt] && !usedPol.has(+alt)) p = +alt;
      else return;
    }
    if (usedPol.has(p)) return;
    usedPol.add(p);
    const pol = info.pol[p];
    const si = (S.soc?.paths || []).map(Number).indexOf(p);
    const idx = si >= 0 ? si : S.clusters.length;
    const hw = pol.freqs?.length ? pol.freqs[pol.freqs.length - 1] : (pol.max || S.soc?.max?.[idx] || 0);
    const cpusStr = pol.cpus?.length ? rangeStr(pol.cpus) : (S.soc?.cpus?.[idx] || '');
    let arch = S.soc?.cores?.[idx] || '';
    // 8Gen2：若本机把 A715+A710 并到同一 policy（如 cpu3-6），文案显示 A715+A710
    if (S.profile === 'SDM8G2' && pol.cpus?.length) {
      const set = new Set(pol.cpus);
      const has715 = [3, 4].some(c => set.has(c));
      const has710 = [5, 6].some(c => set.has(c));
      if (has715 && has710) arch = 'A715+A710';
      else if (has715) arch = 'A715';
      else if (has710) arch = 'A710';
    }
    // 8Gen3：中大核均为 A720 时区分显示
    if (S.profile === 'SDM8G3' && pol.cpus?.length && arch === 'A720') {
      const set = new Set(pol.cpus);
      if ([2, 3, 4].some(c => set.has(c)) && ![5, 6].some(c => set.has(c))) arch = 'A720';
      else if ([5, 6].some(c => set.has(c))) arch = 'A720';
    }
    S.clusters.push({
      key, name: (pol.cpus?.length === 1 && (key === 'Big' || key === 'SuperBig')) ? '超大核' : nm, policy: p,
      cpus: cpusStr,
      arch,
      freqs: pol.freqs || [], hw, govs: pol.govs || []
    });
  });
  S.clusters.sort((a, b) => a.policy - b.policy);
  const cpuNums = Object.values(info.pol).flatMap(x => x.cpus || []);
  S.ncpu = Math.max(8, ...(cpuNums.map(c => c + 1)), 0);
}
const capOf = (m, c) => +S.ini.get(m, c.key + 'CoreMaxFreq', 0);
function parseLive(t) {
  const o = { pol: {}, mode: null, bat: null, pid: '', screen: null };
  t.split('\n').forEach(ln => {
    const f = ln.replace(/\r/g, '').split('|');
    if (f[0] === 'L') o.pol[+f[1]] = { cur: +f[2] || 0, max: +f[3] || 0, gov: f[4] };
    else if (f[0] === 'M') o.mode = (f[1] || '').trim();
    else if (f[0] === 'B') o.bat = { cap: +f[1], temp: +f[2] / 10, st: f[3] };
    else if (f[0] === 'D') o.pid = (f[1] || '').trim();
    else if (f[0] === 'SC') o.screen = { raw: (f[1] || '').trim(), prev: (f[2] || '').trim() };
  });
  return o;
}
function parseExtras(t) {
  const o = { screenEnabled: true, watcherAlive: false, state: '', prev: '', inCall: false, snapExists: false, snapCount: 0, snapAt: '', snapBoot: '',
    tmEnabled: true, tmAlive: false, tmCount: 0, tmSize: 0, tmLast: '',
    sysTuneEnabled: true, sysTuneLast: '', sceneReady: false, sceneMode: '', sceneEntry: false, daemonImpl: 'prebuilt', rustAvail: false };
  String(t || '').split('\n').forEach(ln => {
    const f = ln.replace(/\r/g, '').split('|');
    if (f[0] === 'SA') {
      o.screenEnabled = f[1] !== '0';
      o.watcherAlive = f[2] === '1';
      o.state = (f[3] || '').trim();
      o.prev = (f[4] || '').trim();
      o.inCall = (f[5] || '').trim() === '1';
    } else if (f[0] === 'SNAP') {
      o.snapExists = f[1] === '1';
      o.snapCount = +f[2] || 0;
      o.snapAt = (f[3] || '').trim();
      o.snapBoot = (f[4] || '').trim();
    } else if (f[0] === 'TM') {
      o.tmEnabled = f[1] === '1';
      o.tmAlive = f[2] === '1';
      o.tmCount = +f[3] || 0;
      o.tmSize = +f[4] || 0;
      o.tmLast = (f[5] || '').trim();
    } else if (f[0] === 'ST') {
      o.sysTuneEnabled = f[1] === '1';
      o.sysTuneLast = (f[2] || '').trim();
    } else if (f[0] === 'PC') {
      o.sceneReady = f[1] === '1';
      o.sceneMode = (f[2] || '').trim();
      o.sceneEntry = f[3] === '1';
    } else if (f[0] === 'DI') {
      o.daemonImpl = (f[1] || '').trim() === 'rust' ? 'rust' : 'prebuilt';
      o.rustAvail = f[2] === '1';
    }
  });
  return o;
}
const fmtTime = s => {
  const d = new Date((+s || 0) * 1000);
  if (isNaN(d.getTime()) || !+s) return '';
  const p = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`;
};

/* ───────── 弹层、Toast（返回键可关闭） ───────── */
const layers = [];
addEventListener('popstate', () => { const c = layers.pop(); if (c) c(); });
const layerRoot = () => $('#layer');
function pushLayer(el, onClose) {
  layers.push(() => { el.remove(); scrim?.remove(); onClose?.(); });
  const scrim = document.createElement('div'); scrim.className = 'scrim'; scrim.onclick = () => history.back();
  layerRoot().append(scrim, el); history.pushState({ g: layers.length }, '');
}
function dialog({ title, body, acts }) {
  return new Promise(res => {
    const el = document.createElement('div'); el.className = 'dialog'; el.setAttribute('role', 'dialog');
    el.innerHTML = `<h2>${esc(title)}</h2><div>${body || ''}</div><div class="acts"></div>`;
    let val = null;
    acts.forEach(a => { const b = document.createElement('button'); b.className = `btn press ${a.k || 'text'}`; b.textContent = a.t;
      b.onclick = () => { val = typeof a.v === 'function' ? a.v(el) : a.v; history.back(); }; $('.acts', el).append(b); });
    $$('[data-pick]', el).forEach(b => { b.onclick = () => { val = b.dataset.pick; history.back(); }; });
    pushLayer(el, () => res(val));
  });
}
const confirmD = (title, body, ok = '确定', danger = false) =>
  dialog({ title, body: `<p>${body}</p>`, acts: [{ t: '取消', v: false }, { t: ok, v: true, k: danger ? 'text danger' : 'filled' }] });
let toastT;
function toast(msg, act) {
  $('.snack')?.remove(); clearTimeout(toastT);
  const el = document.createElement('div'); el.className = 'snack' + (S.dirtyCount ? ' up' : ''); el.setAttribute('role', 'status');
  el.innerHTML = `<span class="grow">${esc(msg)}</span>` + (act ? `<button class="btn text press">${esc(act.t)}</button>` : '');
  if (act) $('button', el).onclick = () => { el.remove(); act.fn(); };
  $('#app').append(el); toastT = setTimeout(() => el.remove(), act ? 6000 : 3200);
}

/* ───────── 通用片段 ───────── */
const card = (id, title, sub, body, { collapsible = true, open } = {}) => {
  const o = open ?? !!S.open[id];
  return `<section class="card ${collapsible ? (o ? 'open' : '') : 'flat'}" data-card="${id}">
    <${collapsible ? 'button' : 'div'} class="hd ${collapsible ? 'press' : ''}" ${collapsible ? `data-acc="${id}" aria-expanded="${o}"` : ''}>
      <span class="grow"><div class="t">${title}</div>${sub ? `<div class="s" data-sub>${sub}</div>` : ''}</span>${collapsible ? ic('chev', 'chev') : ''}
    </${collapsible ? 'button' : 'div'}><div class="bd">${body}</div></section>`;
};
const modCls = (s, k) => (S.ini.mod(s, k) ? ' mod' : '');
function fSwitch(s, k, title, desc, on = 'true', off = 'false') {
  const v = S.ini.get(s, k) === on;
  return `<div class="item fld${modCls(s, k)}"><div class="grow"><div class="t">${title}</div>${desc ? `<div class="s">${desc}</div>` : ''}</div>
    <button class="switch" role="switch" aria-checked="${v}" aria-label="${esc(title)}" data-t="sw" data-s="${s}" data-k="${k}" data-on="${on}" data-off="${off}"></button></div>`;
}
function fSlider({ s, k, label, sub, min, max, step = 1, unit = '', t = 'sl', c = '', kind = '', stops, ticks = [], dec = 0 }) {
  const raw = +S.ini.get(s, k, 0); let idx, lo, hi, val;
  if (stops) { idx = 0; stops.forEach((f, i) => { if (f <= raw) idx = i; }); min = 0; max = stops.length - 1; step = 1; val = idx; lo = fmtStop(stops[0], kind); hi = fmtStop(stops[max], kind); }
  else { val = clamp(raw, min, max); lo = min + unit; hi = max + unit; }
  const p = max > min ? ((val - min) / (max - min)) * 100 : 0;
  const tk = ticks.map(x => `<i class="tick ${x.cls || ''}" style="left:${max > min ? ((x.v - min) / (max - min)) * 100 : 0}%"></i>`).join('');
  const shown = stops ? fmtStop(stops[idx], kind, true) : (+val).toFixed(dec) + `<u>${unit}</u>`;
  const locked = s === 'fast' && kind === 'Max' && /CoreMaxFreq$/.test(k);
  return `<div class="fld${modCls(s, k)}"><div class="top"><div class="lbl">${label}${sub ? `<small>${sub}</small>` : ''}</div><div class="val" data-v>${shown}</div></div>
    <button type="button" class="slider-display" aria-label="${esc(label)}${locked ? '，极速档自动最高频' : '，点击选择'}" ${locked ? 'disabled' : 'data-t="sliderpick"'} data-s="${s}" data-k="${k}" data-c="${c}" data-kind="${kind}" data-stops="${stops ? stops.join(',') : ''}" data-min="${min}" data-max="${max}" data-step="${step}" data-unit="${esc(unit)}" data-dec="${dec}">
      <span class="slider" style="--p:${p}%"><span class="trk"><span class="fill"></span></span>${tk}<span class="thumb"></span></span>
    </button>
    <div class="legend"><span>${lo}</span><span>${hi}</span></div></div>`;
}
const fmtStop = (f, kind, html) =>
  (kind === 'Min' && f === 0) ? '不限制' : (html ? `${fmtG(f)}<u>GHz</u>` : `${fmtG(f)} GHz`);
const stopsFor = (c, kind) => { const f = S.clusters[c].freqs; return kind === 'Min' ? [0, ...f] : f; };
function fSelect(s, k, label, opts, sub) {
  const cur = S.ini.get(s, k);
  const list = [...new Set(opts.filter(Boolean))];
  const shown = list.includes(cur) ? cur : (list.length ? '请选择可用项' : '未检测到可用项');
  return `<div class="fld${modCls(s, k)}"><div class="lbl">${label}${sub ? `<small>${esc(sub)}</small>` : ''}</div>
    <button type="button" class="field-sel press nm" data-t="pick" data-s="${s}" data-k="${k}" data-opts="${esc(list.join('\u001f'))}" aria-label="${esc(label)}" ${list.length ? '' : 'disabled'}><span class="grow sel-val">${esc(shown)}</span>${ic('chev', 'sel-chev')}</button></div>`;
}
async function openPicker(s, k, label, opts) {
  const cur = S.ini.get(s, k);
  const body = opts.map(o => {
    const on = o === cur;
    return `<button type="button" class="opt press${on ? ' on' : ''}" data-pick="${esc(o)}" role="option" aria-selected="${on}">
      <span class="grow">${esc(o)}</span>${on ? ic('check') : '<span class="ic"></span>'}</button>`;
  }).join('');
  const v = await dialog({ title: label, body: `<div class="opt-list" role="listbox">${body}</div>`, acts: [{ t: '取消', v: null }] });
  if (v != null && v !== cur) {
    setVal(s, k, v);
    if (S.page === 'tune') renderTune();
    else if (S.page === 'log') renderLog();
  }
}
function sliderChoices(d) {
  if (d.kind) return stopsFor(+d.c, d.kind).map(v => ({
    value: String(v),
    label: d.kind === 'Min' && v === 0 ? '不限制' : `${fmtG(v)} GHz`,
  }));
  const min = +d.min, max = +d.max, step = +d.step || 1, dec = +d.dec || 0;
  const precision = Math.min(6, Math.max(dec, ...[min, max, step].map(v => (String(v).split('.')[1] || '').length)));
  const scale = 10 ** precision, start = Math.ceil(min * scale), end = Math.floor(max * scale);
  const increment = Math.max(1, Math.round(step * scale)), choices = [];
  for (let value = start; value <= end; value += increment) {
    const n = Number((value / scale).toFixed(precision));
    choices.push({ value: dec ? n.toFixed(dec) : String(n), label: `${n.toFixed(dec)}${d.unit || ''}` });
  }
  return choices;
}
async function openSliderPicker(d, label) {
  const s = d.s, k = d.k, cur = S.ini.get(s, k), choices = sliderChoices(d);
  const body = choices.map(({ value, label: text }) => {
    const on = Number(value) === Number(cur);
    return `<button type="button" class="opt press${on ? ' on' : ''}" data-pick="${esc(value)}" role="option" aria-selected="${on}">
      <span class="grow">${esc(text)}</span>${on ? ic('check') : '<span class="ic"></span>'}</button>`;
  }).join('');
  const value = await dialog({ title: label, body: `<div class="opt-list" role="listbox">${body}</div>`, acts: [{ t: '取消', v: null }] });
  if (value != null && Number(value) !== Number(cur)) {
    setVal(s, k, value);
    if (S.page === 'tune') renderTune();
  }
}
async function openNumberPicker(d, label) {
  const inputId = `number-choice-${Date.now()}`;
  const current = S.ini.get(d.s, d.k);
  const value = await dialog({
    title: label,
    body: `<label class="number-choice">数值<input id="${inputId}" type="number" inputmode="decimal" min="${d.min}" max="${d.max}" step="any" value="${esc(current)}"></label>`,
    acts: [
      { t: '取消', v: null },
      { t: '确定', k: 'filled', v: el => {
        const input = $(`#${inputId}`, el);
        const number = input && input.value.trim() ? Number(input.value) : NaN;
        return Number.isFinite(number) ? String(clamp(Math.round(number), +d.min, +d.max)) : 'invalid';
      } },
    ],
  });
  if (value === 'invalid') { toast('请输入有效数值'); return; }
  if (value != null && value !== current) {
    setVal(d.s, d.k, value);
    if (S.page === 'tune') renderTune();
  }
}
function fNum(s, k, label, sub, min, max, locked = false) {
  const value = S.ini.get(s, k);
  return `<div class="fld${modCls(s, k)}"><div class="lbl">${label}${sub ? `<small>${esc(sub)}</small>` : ''}</div>
    <button type="button" class="field-sel press nm" ${locked ? 'disabled' : 'data-t="numpick"'} data-s="${s}" data-k="${k}" data-min="${min}" data-max="${max}" aria-label="${esc(label)}${locked ? '，极速档自动最高频' : ''}"><span class="grow sel-val">${esc(value)}</span>${locked ? '' : ic('chev', 'sel-chev')}</button></div>`;
}
function fCores(s, k, label) {
  const sel = new Set(parseCpus(S.ini.get(s, k)));
  const chips = Array.from({ length: S.ncpu }, (_, i) => `<button class="core press ${sel.has(i) ? 'on' : ''}" data-t="core" data-s="${s}" data-k="${k}" data-n="${i}" aria-pressed="${sel.has(i)}">${i}</button>`).join('');
  return `<div class="fld${modCls(s, k)}"><div class="top"><div class="lbl">${label}</div><div class="val" data-v>${esc(S.ini.get(s, k))}</div></div><div class="cores">${chips}</div></div>`;
}

/* ───────── 首页 ───────── */
function renderHome() {
  const p = $('#page-home');
  if (!S.ready) { p.innerHTML = `<div class="skel" style="height:196px;border-radius:28px"></div>`; return; }
  if (S.error) { p.innerHTML = `<div class="note err">${ic('warn')}<div class="grow"><b>${esc(S.error.t)}</b><div>${esc(S.error.d)}</div></div></div><button class="btn tonal press" data-act="reload">${ic('refresh')}重试</button>`; return; }
  const m = MID[S.mode] || MID.balance, soc = S.ini.get('meta', 'name'), pr = S.info.prop;
  p.innerHTML = `
  ${S.running ? '' : `<div class="note err">${ic('warn')}<div class="grow"><b>调度守护进程未运行</b><div>档位设置暂未生效。</div></div><button class="btn text press" data-act="restart">重启</button></div>`}
  <section class="hero mode" style="--mh:${m.hue}" id="hero">
    <div class="row"><div class="grow"><div class="name">${esc(soc)}</div><div class="soc">${esc([pr.soc, pr.dev, pr.and && 'Android ' + pr.and].filter(Boolean).join(' · '))}</div></div></div>
    <div class="big">${ic(m.icon)}<div><div class="lbl">当前模式</div><div class="mname" data-hero-name>${m.name}</div></div></div>
  </section>
  ${S.live?.screen?.prev && MID[S.live.screen.prev] && S.mode === 'powersave' ? `<div class="note">${ic('leaf')}<div class="grow"><b>息屏自动省电中</b><div>已切到省电档，亮屏后将恢复「${esc(MID[S.live.screen.prev].name)}」。</div></div></div>` : ''}
  <p class="hint" style="margin:2px 0 14px">模式切换由 Scene 接管（写入 /data/powercfg.sh）；本页仅显示当前模式与实时频率。${S.extras ? ` Scene：${S.extras.sceneReady ? '接口已部署' : '未检测到 /data/powercfg.json'} · 当前 state=${esc(S.extras.sceneMode || '未知')}` : ''}</p>
  <h2 class="sec">实时频率</h2>
  <section class="card" id="live">${S.clusters.map((c, i) => `
    <div class="cl" data-cl="${i}"><div class="hd"><div class="nm">${c.name}<small>cpu${c.cpus}${c.arch ? ' · ' + c.arch : ''} · p${c.policy}</small></div><div class="cf"><span data-cur>–</span><u>GHz</u></div></div>
      <div class="bar"><div class="cur" data-barcur style="width:0"></div><div class="tk" data-tk style="left:0"></div></div>
      <div class="meta"><span>硬件 ${fmtG(c.hw)}</span><span data-gov></span><span data-pct></span></div></div>`).join('')}
    <div class="legend-row"><span><b></b>当前</span><span><b class="l"></b>系统允许上限</span></div>
    <div class="chips" style="margin-top:12px" id="chips"></div>
  </section>
  <h2 class="sec">采样曲线</h2>
  <section class="card" id="tmcard">
    <div class="seg" role="tablist">${[['temp', '温度'], ['cap', '电量'], ['freq', '频率'], ['all', '全部']].map(([k, n]) => `<button class="press ${S.chartMetric === k ? 'on' : ''}" data-chart="${k}" role="tab">${n}</button>`).join('')}</div>
    <div class="chips" style="margin-top:8px">${[['1h', '1 小时'], ['6h', '6 小时'], ['24h', '24 小时'], ['all', '全部']].map(([k, n]) => `<button class="chip press ${S.chartRange === k ? 'sel' : ''}" data-range="${k}">${n}</button>`).join('')}
      <button class="chip press" data-chartexp="csv">导出 CSV</button><button class="chip press" data-chartexp="svg">导出 SVG</button></div>
    <div id="tmchart" style="margin-top:10px;min-height:120px;color:var(--primary)"><div class="hint">加载采样数据…</div></div>
    <div class="hint" id="tmhint" style="margin-top:6px"></div>
  </section>`;
  tickPaint();
  loadTelemetryChart();
}
const pct = (v, max) => (max ? clamp((v / max) * 100, 0, 100) : 0).toFixed(1);
function tickPaint() {
  const L = S.live; if (!L || S.page !== 'home') return;
  S.clusters.forEach((c, i) => {
    const el = $(`[data-cl="${i}"]`); const d = L.pol[c.policy]; if (!el || !d) return;
    $('[data-cur]', el).textContent = fmtG(d.cur);
    $('[data-barcur]', el).style.width = pct(d.cur, c.hw) + '%';
    const tk = $('[data-tk]', el);
    if (tk) { tk.style.left = pct(d.max, c.hw) + '%'; tk.style.display = d.max > 0 ? '' : 'none'; }
    $('[data-gov]', el).textContent = d.gov || '';
    const pc = $('[data-pct]', el); if (pc) pc.textContent = d.max > 0 ? `占上限 ${Math.round(d.cur / d.max * 100)}%` : '';
  });
  const ch = $('#chips'); if (!ch) return; const b = L.bat;
  const charging = b && /^(Charging|Full)$/i.test(String(b.st || '').trim());
  ch.innerHTML = (b && !isNaN(b.cap) ? `<span class="chip static">${ic('battery')}${b.cap}%${charging ? ' 充电中' : ''}</span><span class="chip static">${ic('thermo')}${b.temp.toFixed(1)} °C</span>` : '') +
    `<span class="chip static">${ic('cpu')}${esc(S.clusters[0] && L.pol[S.clusters[0].policy]?.gov || '')}</span>`;
}
function paintConn() {
  const c = $('#conn'); const ok = S.running;
  c.className = 'chip ' + (S.demo ? 'static' : ok ? 'ok' : 'bad');
  c.innerHTML = `<i></i><span>${S.demo ? '演示模式' : S.error ? '未连接' : ok ? '运行中' : '未运行'}</span>`;
  $('#subtitle').textContent = S.ini ? [S.ini.get('meta', 'name'), S.info?.mod?.ver].filter(Boolean).join(' · ') : '正在连接…';
}
async function pollLive() {
  if (!S.ready || S.error || document.hidden) return;
  const L = parseLive(await api.live()); S.live = L;
  const run = !!L.pid; let again = false, modeChanged = false;
  if (run !== S.running) { S.running = run; again = true; }
  if (L.mode && L.mode !== S.mode && MID[L.mode]) { S.mode = L.mode; S.edit = L.mode; again = true; modeChanged = true; }
  if (modeChanged) {
    if (S.page === 'tune') renderTune();
    if (S.page === 'set') refreshExtras().then(() => { if (S.page === 'set') renderSet(); });
  }
  if (again) { applyTheme(); paintConn(); if (S.page === 'home') renderHome(); else if (S.page === 'tune' && !modeChanged) renderTune(); }
  else if (S.page === 'home') tickPaint();
}
/* ───────── 调校页 ───────── */
function renderTune() {
  const p = $('#page-tune'); if (!S.ready || S.error) { p.innerHTML = ''; return; }
  p.innerHTML = `<label class="search" style="margin-bottom:10px">${ic('search')}<input id="tuneq" type="search" placeholder="搜索参数名称/键名" value="${esc(S.tuneQ || '')}" aria-label="搜索参数"></label><div class="tabs" role="tablist"><button class="press ${S.tab === 'mode' ? 'on' : ''}" data-tab="mode" role="tab">模式参数</button><button class="press ${S.tab === 'global' ? 'on' : ''}" data-tab="global" role="tab">全局功能</button></div>` +
    (S.tab === 'mode' ? modeTab() : globalTab());
}
function modeTab() {
  const m = S.edit, I = S.ini;
  const chips = MODES.map(x => `<button class="press ${x.id === m ? 'sel' : ''}" data-edit="${x.id}" aria-pressed="${x.id === m}">${ic(x.icon)}<span>${x.name}</span>${x.id === S.mode ? '<i class="cur" aria-label="当前生效模式"></i>' : ''}</button>`).join('');
  const freq = S.clusters.map((c, i) => c.freqs.length ? fSlider({ s: m, k: c.key + 'CoreMaxFreq', t: 'fq', c: i, kind: 'Max', stops: c.freqs,
      label: c.name, sub: `cpu${c.cpus}${c.arch ? ' · ' + c.arch : ''}`,
      ticks: [] })
    : fNum(m, c.key + 'CoreMaxFreq', c.name + ' 模式上限', 'kHz', 0, 5000000, m === 'fast')).join('');
  const sum = S.clusters.map(c => fmtG(capOf(m, c))).join(' / ');
  const actSum = S.clusters.map(c => { const d = S.live && S.live.pol ? S.live.pol[c.policy] : null; return d ? fmtG(d.max) : '–'; }).join(' / ');
  const gv = I.get(m, 'scaling_governor');
  const govs = S.clusters.length ? S.clusters[0].govs.filter(g => S.clusters.every(c => c.govs.includes(g))) : [];
  const pars = []; for (let n = 1; n <= 12; n++) { const nm = I.get('ParamSchedPath', 'ParamSchedPath' + n); if (nm) pars.push([n, nm]); }
  const gov = fSelect(m, 'scaling_governor', '调速器', govs, '决定 CPU 频率如何跟随负载变化') +
    (pars.length ? `<div class="param-stack">${pars.map(([n, nm]) => {
      const meta = PARAM[nm] || [nm, ''];
      if (nm === 'up_rate_limit_us' || nm === 'down_rate_limit_us')
        return fSlider({ s: m, k: 'ParamSched' + n, label: meta[0], sub: meta[1], min: 0, max: 30000, step: 250, unit: ' µs' });
      return fNum(m, 'ParamSched' + n, meta[0], meta[1], 0, 1000000);
    }).join('')}</div>` : '');
  const uc = (lbl, a, b) => fSlider({ s: m, k: a, label: lbl + ' uclamp.min', min: 0, max: 100, unit: '%' }) + fSlider({ s: m, k: b, label: lbl + ' uclamp.max', min: 0, max: 100, unit: '%' });
  const g = k => I.get(m, k);
  const usum = `前台应用 ${g('UclampTopAppMin')}–${g('UclampTopAppMax')} · 前台 ${g('UclampForeGroundMin')}–${g('UclampForeGroundMax')} · 后台 ${g('UclampBackGroundMin')}–${g('UclampBackGroundMax')}`;
  const mins = S.clusters.filter(c => I.has(m, c.key + 'CoreMinFreq') && c.freqs.length).map((c, i) => fSlider({ s: m, k: c.key + 'CoreMinFreq', t: 'fq', c: S.clusters.indexOf(c), kind: 'Min', stops: [0, ...c.freqs], label: c.name + ' 频率下限' })).join('');
  return `<div class="mode-pick" role="tablist" aria-label="选择要调校的模式">${chips}</div>
  <div style="display:flex;gap:8px;align-items:center;margin:2px 0 10px"><p class="hint" style="margin:0;flex:1">当前生效档位由 Scene 切换；此处仅编辑所选档位的参数，保存后由守护进程应用。</p><button class="btn tonal press" data-act="resetmode">重置本档为默认</button></div>
  ${card('freq', '频率上限', sum + ' GHz（实际 ' + actSum + ' GHz）', (m === 'fast' ? '<p class="hint">极速档安装时按设备可读取的最高频点自动校准；信息不可读时保留配置值。</p>' : '') + freq)}
  ${card('gov', '调速器与响应', gv, gov)}
  ${card('uclamp', '负载约束 (uclamp)', usum,
    uc('前台应用', 'UclampTopAppMin', 'UclampTopAppMax') + fSwitch(m, 'UclampTopApplatency_sensitive', '前台应用延迟敏感', '优先低延迟唤醒，更跟手但更耗电', '1', '0') +
    uc('前台', 'UclampForeGroundMin', 'UclampForeGroundMax') + uc('后台', 'UclampBackGroundMin', 'UclampBackGroundMax'))}
  ${card('io', '存储与网络', '', fSwitch(m, 'ufsClkGate', 'UFS 时钟门控', '空闲时关闭 UFS 时钟省电，高负载档建议关闭') + fSwitch(m, 'NetWorkOpt', '网络优化', '降低网络收发延迟，略增功耗'))}
  ${mins ? card('min', '频率下限（高级）', '一般保持“不限制”', mins) : ''}`;
}
function globalTab() {
  const I = S.ini;
  const sw = SWITCHES.filter(x => I.has(x[0], x[1]) &&
    (x[1] !== 'AdjIOScheduler' || S.info.ioc.scheduler && S.info.ios.length) &&
    (x[1] !== 'CpuIdleScaling_Governor' || S.info.idleWritable && S.info.idle.length)).map(x => fSwitch(...x)).join('');
  const lb = I.get('function', 'LaunchBoost') === 'true';
  const io = S.info.ios;
  const idle = S.info.idle;
  const ioc = S.info.ioc;
  const ioInvalid = I.get('function', 'AdjIOScheduler') === 'true' && (!io.length || !io.includes(I.get('IO_Settings', 'Scheduler')));
  const idleInvalid = I.get('function', 'CpuIdleScaling_Governor') === 'true' &&
    (!S.info.idleWritable || !idle.length || !idle.includes(I.get('CpuIdle', 'current_governor')));
  const ioHint = ioInvalid ? '当前配置在本机不可用；请选择检测到的选项，或关闭 I/O 调度优化。' :
    io.length ? `本机 ${ioc.queues} 个队列共同支持：${io.join('、')}` : '未检测到所有 I/O 队列共同支持且可写的调度器；该功能开关已隐藏。';
  const idleHint = idleInvalid ? '当前配置在本机不可用；请选择检测到的选项，或关闭自定义 CPU 空闲调速器。' :
    idle.length ? `可用：${idle.join('、')}；当前：${S.info.idleCurrent || '未知'}。切换是否生效仍以设备内核为准。` : '未检测到可写的 CPUIdle governor 接口；该功能开关已隐藏。';
  const ioField = io.length ? fSelect('IO_Settings', 'Scheduler', 'I/O 调度器', io, ioHint) :
    `<div class="fld"><div class="lbl">I/O 调度器</div><small class="hint">${esc(ioHint)}</small></div>`;
  const ioTuneField = ioc.scheduler && ioc.tuning
    ? fSwitch('IO_Settings', 'IO_optimization', 'I/O 队列优化', `检测到 ${ioc.tuned}/${ioc.queues} 个队列的 iostats / nomerges 节点可读写；实际写入仍受内核权限策略约束。`)
    : `<div class="fld"><div class="lbl">I/O 队列优化<small>${!ioc.scheduler ? '不支持：没有所有队列共同支持且可写的 I/O scheduler，开关已隐藏。' : '不支持：缺少可读写的 iostats / nomerges 节点，开关已隐藏。'}</small></div></div>`;
  const idleField = idle.length && S.info.idleWritable ? fSelect('CpuIdle', 'current_governor', 'CPU 空闲调速器', idle, idleHint) :
    `<div class="fld"><div class="lbl">CPU 空闲调速器<small>${esc(idleHint)}</small></div></div>`;
  const grp = [['top_app', '前台应用'], ['foreground', '前台'], ['restricted', '受限'], ['system_background', '系统后台'], ['background', '后台']]
    .filter(x => I.has('Cpuset', x[0])).map(x => fCores('Cpuset', x[0], x[1])).join('');
  const topo = S.clusters.map(c => `${c.name} ${c.cpus}`).join(' · ');
  return `${card('sw', '核心功能', '', sw, { collapsible: false })}
  ${lb ? card('lb', '应用启动加速', '启动应用时短暂提频', fSlider({ s: 'LaunchBoost', k: 'BoostRateMs', label: '加速时长', min: 200, max: 3000, step: 100, unit: ' ms' }) +
    fSlider({ s: 'LaunchBoost', k: 'FreqMulti', label: '频率倍数', min: 1, max: 2, step: 0.05, dec: 2, unit: '×' }) +
    fSlider({ s: 'LaunchBoost', k: 'UclampTopAppBoostMin', label: '前台应用 uclamp 下限', min: 0, max: 100, unit: '%' }), { open: true }) : ''}
  ${card('cpuset', '核心分组 (cpuset)', '决定各类进程可使用哪些核心', grp + `<p class="hint" style="margin-top:8px">${esc(topo)}</p>`)}
  ${card('io2', 'I/O 与空闲', '', ioField + ioTuneField + idleField)}
  ${card('eas', 'CFS / EAS 参数（高级）', '一般无需改动', I.keys('EasSchedulerValue').map(k => fNum('EasSchedulerValue', k, k, '', 0, 100000000)).join(''))}`;
}

/* ───────── 字段事件 ───────── */
const dirtyN = () => (S.ini ? S.ini.changes().length : 0);
let raf = 0;
const soonDirty = () => { cancelAnimationFrame(raf); raf = requestAnimationFrame(renderDirty); };
function setVal(s, k, v, el) {
  S.ini.set(s, k, v); el?.closest('.fld')?.classList.toggle('mod', S.ini.mod(s, k)); soonDirty();
  if (s === 'function' && k === 'LaunchBoost') renderTune();
}
function toggleCore(el) {
  const s = el.dataset.s, k = el.dataset.k, n = +el.dataset.n, set = new Set(parseCpus(S.ini.get(s, k)));
  set.has(n) ? set.delete(n) : set.add(n);
  if (!set.size) { toast('至少保留一个核心'); return; }
  const v = rangeStr([...set]); el.classList.toggle('on'); el.setAttribute('aria-pressed', set.has(n));
  $('[data-v]', el.closest('.fld')).textContent = v; setVal(s, k, v, el);
}

/* ───────── 保存条 / 保存 / 放弃 ───────── */
function renderDirty() {
  const n = dirtyN(); S.dirtyCount = n; const box = $('#dirty');
  $('#nav [data-nav="tune"] .badge')?.toggleAttribute('hidden', !n);
  $$('.page').forEach(p => p.classList.toggle('has-bar', n > 0));
  if (!n) { box.innerHTML = ''; return; }
  const txt = `${n} 项未保存`;
  if ($('.dirtybar', box)) { $('.dirtybar .grow', box).textContent = txt; return; }
  box.innerHTML = `<div class="dirtybar"><span class="grow">${txt}</span><button class="btn text press" data-act="discard">放弃</button><button class="btn filled press" data-act="save" ${S.saving ? 'disabled' : ''}>保存并应用</button></div>`;
}
async function save() {
  if (S.saving) return;
  if (!dirtyN()) { toast('没有需要保存的更改'); return; }
  if (S.ini.get('function', 'AdjIOScheduler') === 'true' &&
      (!S.info.ios.length || !S.info.ios.includes(S.ini.get('IO_Settings', 'Scheduler')))) {
    toast('I/O 调度器配置在本机不可用；请选择设备支持项或关闭 I/O 调度器。'); return;
  }
  if (S.ini.get('IO_Settings', 'IO_optimization') === 'true' && (!S.info.ioc.scheduler || !S.info.ioc.tuning)) {
    toast('I/O scheduler 或队列优化节点在本机不可用；请关闭该功能后再保存。'); return;
  }
  if (S.ini.get('function', 'CpuIdleScaling_Governor') === 'true' &&
      (!S.info.idleWritable || !S.info.idle.length || !S.info.idle.includes(S.ini.get('CpuIdle', 'current_governor')))) {
    toast('CPU 空闲调速器配置在本机不可用；请选择设备支持项或关闭该功能。'); return;
  }
  S.saving = true; renderDirty();
  try {
    const text = sanitizeConfig(S.ini.toString());
    const ok = await api.writeConfig(text);
    if (!ok) { toast('保存失败：无法写入 config.ini'); return; }
    S.ini = new Ini(text); S.ini.commit(); S.iniText = text;
    let restartResult;
    try { restartResult = await api.restart(); }
    catch (e) { restartResult = { running: false, error: String(e) }; }
    S.running = restartResult.running;
    paintConn(); renderDirty(); rerenderAll();
    toast(restartResult.running ? '已保存并应用' :
      `已保存，但守护进程重启失败${restartResult.error ? `：${restartResult.error}` : ''}`);
    setTimeout(pollLive, 600);
    setTimeout(pollLive, 1500);
  } catch (e) {
    toast('保存出错：' + (e && e.message ? e.message : e));
  } finally {
    S.saving = false; renderDirty();
  }
}
async function discard() {
  if (!await confirmD('放弃更改？', `将丢弃 ${dirtyN()} 项未保存的修改。`, '放弃', true)) return;
  S.ini = new Ini(S.iniText); rerenderAll(); renderDirty();
}

/* ───────── 日志页 ───────── */
const LV = [['ALL', '全部'], ['ERROR', '错误'], ['WARNING', '警告'], ['INFO', '信息'], ['DEBUG', '调试']];
function parseLog(t) {
  return t.split('\n').map(l => l.replace(/\r/g, '')).filter(Boolean).map(l => {
    const m = l.match(/^\[?(\d{4}-\d\d-\d\d[ T](\d\d:\d\d:\d\d))\]?\s*(DEBUG|INFO|WARN(?:ING)?|ERROR)?\s*:?\s*(.*)$/i);
    if (!m) return { lv: 'INFO', t: '', m: l };
    let lv = (m[3] || 'INFO').toUpperCase(); if (lv === 'WARN') lv = 'WARNING';
    return { lv, t: m[2], m: m[4] };
  });
}
async function loadLog(scroll) {
  const raw = await api.readLog(S.logSrc);
  if (raw === S.logRaw && !scroll) return;
  S.logRaw = raw;
  const m = $('#main');
  const atBottom = m && (m.scrollHeight - m.scrollTop - m.clientHeight < 96);
  S.logs = parseLog(raw);
  if (S.page === 'log') { renderLog(); if (scroll || (S.logAuto && atBottom)) m.scrollTop = m.scrollHeight; }
}
function renderLog() {
  const p = $('#page-log'); if (!S.ready || S.error) { p.innerHTML = ''; return; }
  if (!S.logs) { p.innerHTML = '<div class="skel" style="height:320px;border-radius:16px"></div>'; return; }
  const svc = S.logSrc === 'service';
  const cnt = k => (k === 'ALL' ? S.logs.length : S.logs.filter(x => x.lv === k).length);
  const q = S.logQ.trim().toLowerCase();
  const MODF = { SCREEN: '[screen]', SNAPSHOT: 'snapshot', SYSTUNE: '[systune]', TELEMETRY: '[telemetry]' };
  const rows = S.logs.filter(x => (S.logLv === 'ALL' || x.lv === S.logLv) && (S.logMod === 'ALL' || (x.m + ' ' + x.lv).toLowerCase().includes((MODF[S.logMod] || '').toLowerCase())) && (!q || x.m.toLowerCase().includes(q)));
  const lvlTag = lv => lv === 'WARNING' ? 'WARN' : lv === 'ERROR' ? 'ERR' : lv === 'DEBUG' ? 'DBG' : 'INFO';
  p.innerHTML = `
  <div class="logtools">
    <label class="search">${ic('search')}<input id="q" type="search" placeholder="搜索日志关键字（如 policy、errno、模式）" value="${esc(S.logQ)}" aria-label="搜索日志"></label>
    <div class="logactions">
      <button class="btn tonal press" data-act="refreshlog">${ic('refresh')}刷新</button>
      <button class="btn tonal press ${S.logAuto ? 'on' : ''}" data-act="logauto">${ic('auto')}自动刷新 ${S.logAuto ? '开' : '关'}</button>
      <button class="btn tonal press" data-act="exportlog">${ic('save')}导出</button>
      <button class="btn tonal press" data-act="copylog">${ic('copy')}复制</button>
      <button class="btn tonal press danger" data-act="clearlog">${ic('trash')}清空</button>
    </div>
    <div class="seg logseg" role="tablist">
      <button class="press ${!svc ? 'on' : ''}" data-logsrc="daemon" role="tab">调度日志</button>
      <button class="press ${svc ? 'on' : ''}" data-logsrc="service" role="tab">服务日志</button>
    </div>
    <div class="chips logchips" aria-label="模块过滤">${[['ALL', '全部模块'], ['SCREEN', '屏幕感知'], ['SNAPSHOT', '快照'], ['SYSTUNE', '系统补全'], ['TELEMETRY', '数据采样']].map(([k, n]) => `<button class="chip press ${S.logMod === k ? 'sel' : ''}" data-logmod="${k}">${n}</button>`).join('')}</div>
    <div class="chips logchips" aria-label="级别过滤">${LV.map(([k, n]) => `<button class="chip press ${S.logLv === k ? 'sel' : ''}" data-lv="${k}">${n} ${cnt(k)}</button>`).join('')}</div>
    <div class="logmeta">显示 ${rows.length} / ${S.logs.length} 条${S.logAuto ? ' · 每 3 秒自动刷新' : ''} · 最新日志在下方</div>
  </div>
  ${rows.length ? `<div class="logs mono">${rows.map(x => `<div class="ln ${x.lv}"><span class="lvl">${lvlTag(x.lv)}</span>${x.t ? `<time>${x.t.slice(0, 8)}</time>` : '<time class="nt">--:--:--</time>'}<span class="msg">${esc(x.m)}</span></div>`).join('')}</div>`
    : `<div class="empty">${ic('doc')}<div>${S.logs.length ? '没有符合条件的日志' : '暂无日志'}</div><div class="hint">${S.logs.length ? '试试切换模块/级别或清空搜索关键字' : (svc ? '服务日志记录开机服务、屏幕状态感知与快照还原事件' : '将日志级别调到 DEBUG 可记录更多细节')}</div></div>`}
  ${svc ? `<p class="hint" style="margin-top:12px">服务日志记录开机服务、屏幕状态感知（[screen]）、系统补全（[systune]）与快照还原事件；调度日志级别在下方设置。</p>`
    : `<h2 class="sec">日志设置</h2>${card('lvl', '日志级别', S.ini.get('meta', 'loglevel'), fSelect('meta', 'loglevel', '记录级别', ['DEBUG', 'INFO', 'WARNING', 'ERROR'], '修改后需“保存并应用”'))}`}`;
  const qi = $('#q'); if (qi && (S.keepFocus || (document.activeElement && document.activeElement.id === 'q'))) { qi.focus(); qi.setSelectionRange(qi.value.length, qi.value.length); }
}

/* ───────── 设置页 ───────── */
function renderSet() {
  const p = $('#page-set'); if (!S.ready || S.error) { p.innerHTML = ''; return; }
  const th = [['auto', '跟随系统', 'auto'], ['light', '浅色', 'sun'], ['dark', '深色', 'moon']];
  const dark = document.documentElement.classList.contains('dark');
  const ex = S.extras;
  const saOn = ex ? ex.screenEnabled : true;
  const saBits = [];
  if (ex) saBits.push(`监听${ex.watcherAlive ? '运行中' : '未运行'}`);
  if (ex && ex.state === 'off') saBits.push('当前息屏');
  else if (ex && ex.state === 'on') saBits.push('当前亮屏');
  if (ex && ex.inCall) saBits.push('通话中保持档位');
  if (ex && ex.prev && MID[ex.prev]) saBits.push('待恢复' + MID[ex.prev].name);
  const saSub = `息屏自动切省电、亮屏恢复原档位；通话中保持档位、防抖 2 秒、息屏延迟 3 秒、充电/音频/导航时跳过${saBits.length ? ' · ' + saBits.join(' · ') : ''}；开关立即生效，无需重启`;
  const snapSub = ex && ex.snapExists
    ? `已保存 ${ex.snapCount} 项原始值${ex.snapAt ? ' · ' + fmtTime(ex.snapAt) : ''}；异常退出与卸载时自动还原`
    : '尚未生成；开机服务启动守护进程前自动采集，异常退出与卸载时自动还原';
  const tmOn = ex ? ex.tmEnabled : true;
  const tmBits = [];
  if (ex) {
    tmBits.push(`监听${ex.tmAlive ? '运行中' : '未运行'}`);
    tmBits.push(`${ex.tmCount} 条样本`);
    if (ex.tmSize) tmBits.push(`${(ex.tmSize / 1024).toFixed(1)} KB`);
    if (ex.tmLast) tmBits.push('最近 ' + ex.tmLast.slice(0, 19).replace('T', ' '));
  }
  const tmSub = `每 60 秒记录档位/频率/电量/温度到 telemetry/status.csv${tmBits.length ? ' · ' + tmBits.join(' · ') : ''}；开关约 10 秒内生效`;
  const stOn = ex ? ex.sysTuneEnabled : true;
  const stSub = `补全守护进程无法写入的节点：I/O 队列、VM 内存（按 RAM 分档）、WALT、网络、CPUIdle${ex && ex.sysTuneLast ? ' · 上次 ' + ex.sysTuneLast.replace('|', ' @ ') : ''}；修改后下次切档/开机生效`;
  const sceneSub = ex
    ? `接口 ${ex.sceneReady ? '已部署 /data/powercfg.json' : '未检测到 /data/powercfg.json'} · 入口 ${ex.sceneEntry ? '/data/powercfg.sh 可用' : '/data/powercfg.sh 缺失'} · state 当前值：${ex.sceneMode || '未知'}`
    : '读取中…';
  p.innerHTML = `
  <h2 class="sec">外观</h2>
  <section class="card"><div class="seg" role="radiogroup">${th.map(([k, n, i]) => `<button class="press ${prefs.theme === k ? 'on' : ''}" data-theme="${k}" role="radio" aria-checked="${prefs.theme === k}">${ic(i)}${n}</button>`).join('')}</div>
    ${dark ? `<div class="item"><div class="grow"><div class="t">纯黑背景</div><div class="s">OLED 屏幕更省电</div></div><button class="switch" role="switch" aria-checked="${prefs.amoled}" data-pref="amoled" aria-label="纯黑背景"></button></div>` : ''}
    <div class="item" style="margin-top:8px"><div class="grow"><div class="t">主题色跟随调度模式</div><div class="s">开启后界面主色随省电/均衡/性能/极速变化</div></div>
      <button class="switch" role="switch" aria-checked="${prefs.seedMode}" data-pref="seedMode" aria-label="主题色跟随调度模式"></button></div>
    <div class="lbl" style="margin-top:12px;font-weight:500">固定主题色</div><div class="hint">关闭上方开关后生效</div>
    <div class="swatches">${HUES.map(([h, n]) => `<button class="sw-dot ${!prefs.seedMode && prefs.seed === h ? 'on' : ''}" style="--sh:${h}" data-seed="${h}" aria-label="${n}" ${prefs.seedMode ? 'disabled' : ''}>${ic('check')}</button>`).join('')}</div></section>
  <h2 class="sec">配置</h2>
  <section class="card" style="padding-top:4px;padding-bottom:4px">
    <div class="item"><div class="grow"><div class="t">守护进程</div><div class="s">Rust 版（MW_CpuSpeedController-rs）· 状态见「关于」</div></div></div>
    <button class="item press" data-act="backup">${ic('down')}<div class="grow"><div class="t">备份当前配置</div><div class="s">保存一份带时间戳的副本</div></div></button>
    <button class="item press" data-act="restore">${ic('history')}<div class="grow"><div class="t">从备份恢复</div><div class="s">选择备份或上次保存前的版本</div></div></button>
    <button class="item press" data-act="restoreDefault">${ic('undo')}<div class="grow"><div class="t">恢复出厂配置</div><div class="s">还原为模块为本机生成的默认档位</div></div></button>
    <button class="item press" data-act="cfgcheck">${ic('doc')}<div class="grow"><div class="t">配置校验与差异</div><div class="s">对比默认模板，检查未知键与设备不支持的参数</div></div></button>
    <button class="item press" data-act="snapview">${ic('info')}<div class="grow"><div class="t">查看接管前快照</div><div class="s">显示快照项数、时间与文件路径</div></div></button>
    <button class="item press" data-act="snaprestore">${ic('history')}<div class="grow"><div class="t">手动还原接管前快照</div><div class="s">将快照中的原始 sysfs 值写回（排查/卸载前使用）</div></div></button>
    <button class="item press" data-act="diag">${ic('save')}<div class="grow"><div class="t">导出诊断包</div><div class="s">打包 config.ini、日志、关键 sysfs 与状态到 $SD/diag-*.tar.gz</div></div></button>
    <button class="item press" data-act="exportcfg">${ic('down')}<div class="grow"><div class="t">导出当前配置</div><div class="s">复制 config.ini 到 $SD/config-export-*.ini</div></div></button>
    <button class="item press" data-act="delbak">${ic('trash')}<div class="grow"><div class="t">删除旧备份</div><div class="s">清理 config.ini.bak.* / config.ini.last</div></div></button>
    <button class="item press" data-act="restart">${ic('power')}<div class="grow"><div class="t">重启调度守护进程</div><div class="s">${S.running ? '当前运行中' : '当前未运行'}</div></div></button></section>
  <h2 class="sec">附加功能</h2>
  <section class="card" style="padding-top:4px;padding-bottom:4px">
    <div class="item"><div class="grow"><div class="t">屏幕状态感知</div><div class="s">${esc(saSub)}</div></div><button class="switch" role="switch" aria-checked="${saOn}" data-act="togglescreen" aria-label="屏幕状态感知"></button></div>
    <div class="item"><div class="grow"><div class="t">数据采样</div><div class="s">${esc(tmSub)}</div></div><button class="switch" role="switch" aria-checked="${tmOn}" data-act="toggletm" aria-label="数据采样"></button></div>
    <div class="item"><div class="grow"><div class="t">系统参数补全</div><div class="s">${esc(stSub)}</div></div><button class="switch" role="switch" aria-checked="${stOn}" data-act="togglesys" aria-label="系统参数补全"></button></div>
    <div class="item"><div class="grow"><div class="t">Scene 接口状态</div><div class="s">${esc(sceneSub)}</div></div></div>
    <div class="item"><div class="grow"><div class="t">接管前原始状态快照</div><div class="s">${esc(snapSub)}</div></div></div>
  </section>
  <h2 class="sec">关于</h2>
  <section class="card">
    <div class="kv"><span>模块</span><span>G_CTS ${esc(S.info.mod.ver || '')}</span></div>
    <div class="kv"><span>处理器</span><span>${esc(S.ini.get('meta', 'name'))}${S.profile ? ' · ' + S.profile : ''}</span></div>
    <div class="kv"><span>内核</span><span>${esc(S.info.prop.kern || '')}</span></div>
    <div class="kv"><span>作者</span><span>Ghost（基于 MoWei 二改）</span></div>
    <div class="kv"><span>守护进程状态</span><span>${esc(S.dstatus ? `${S.dstatus.impl === 'rust' ? 'Rust ' + (S.dstatus.version || '') : '预编译'} · 模式 ${S.dstatus.mode || '?'} · 警告 ${S.dstatus.warnings || 0}${S.dstatus.last_error ? ' · 最近错误：' + S.dstatus.last_error : ''}` : '读取中…')}</span></div>
    <p class="hint" style="margin:8px 0 0">本模块不内置模式切换入口；模式由 Scene 等外部工具通过 /data/powercfg.sh 接管。守护进程为 Rust 实现，本页面用于查看状态、日志与调校参数。</p></section>`;
}
/* ───────── 采样曲线（纯前端，读取 telemetry/status.csv） ───────── */
function parseCsvLine(line) {
  const out = []; let cur = '', q = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (q) {
      if (ch === '"') { if (line[i + 1] === '"') { cur += '"'; i++; } else q = false; }
      else cur += ch;
    } else if (ch === '"') q = true;
    else if (ch === ',') { out.push(cur); cur = ''; }
    else cur += ch;
  }
  out.push(cur);
  return out;
}
function chartSvg(points, unit, colorVar) {
  const W = 600, H = 150, L = 42, R = 12, T = 12, B = 22;
  if (points.length < 2) return `<div class="hint">样本不足（至少需要 2 条，每 60 秒采样一次）</div>`;
  const vals = points.map(p => p.v);
  let mn = Math.min(...vals), mx = Math.max(...vals);
  if (mn === mx) { mn -= 1; mx += 1; }
  const pad = (mx - mn) * 0.12; mn -= pad; mx += pad;
  const px = i => L + (i / (points.length - 1)) * (W - L - R);
  const py = v => T + (1 - (v - mn) / (mx - mn)) * (H - T - B);
  const poly = points.map((p, i) => `${px(i).toFixed(1)},${py(p.v).toFixed(1)}`).join(' ');
  const grid = [0, 0.5, 1].map(t => {
    const y = (T + t * (H - T - B)).toFixed(1);
    const v = (mx - t * (mx - mn));
    return `<line x1="${L}" y1="${y}" x2="${W - R}" y2="${y}" stroke="currentColor" stroke-opacity=".15" stroke-dasharray="3 3"/><text x="${L - 5}" y="${+y + 3}" text-anchor="end" font-size="10" fill="currentColor" fill-opacity=".6">${v.toFixed(v >= 100 ? 0 : 1)}</text>`;
  }).join('');
  const first = points[0], last = points[points.length - 1];
  const hm = t => { const d = new Date(t * 1000); return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`; };
  const lastDot = `<circle cx="${px(points.length - 1).toFixed(1)}" cy="${py(last.v).toFixed(1)}" r="3" fill="currentColor"/>`;
  return `<svg viewBox="0 0 ${W} ${H}" width="100%" height="150" role="img" aria-label="采样曲线">
    ${grid}${poly ? `<polyline points="${poly}" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>` : ''}${lastDot}
    <text x="${L}" y="${H - 5}" font-size="10" fill="currentColor" fill-opacity=".6">${hm(first.t)}</text>
    <text x="${W - R}" y="${H - 5}" text-anchor="end" font-size="10" fill="currentColor" fill-opacity=".6">${hm(last.t)} · ${last.v.toFixed(last.v >= 100 ? 0 : 1)}${unit}</text>
  </svg>`;
}
async function loadTelemetryChart() {
  if (S.page !== 'home' || !S.ready || S.error) return;
  let csv = '';
  try { csv = await api.telemetryCsv(); } catch { /* ignore */ }
  const box = $('#tmchart'), hint = $('#tmhint');
  if (!box) return;
  const lines = String(csv || '').replace(/\r/g, '').split('\n').filter(x => x.trim());
  if (lines.length < 3) {
    box.innerHTML = '<div class="hint">暂无采样数据（数据采样默认开启，每 60 秒记录一条）</div>';
    if (hint) hint.textContent = '';
    return;
  }
  const rows = [];
  for (let i = 1; i < lines.length; i++) {
    const f = parseCsvLine(lines[i]);
    const epoch = +f[1]; if (!epoch || isNaN(epoch)) continue;
    const tempRaw = +f[4]; const cap = +f[3];
    const temp = isFinite(tempRaw) ? (tempRaw > 1000 ? tempRaw / 1000 : tempRaw / 10) : NaN;
    let sum = 0, cnt = 0;
    for (let p = 6; p <= 13; p++) { const v = +String(f[p] || '').split('/')[0]; if (v > 0) { sum += v; cnt++; } }
    rows.push({ t: epoch, temp, cap, freq: cnt ? sum / cnt / 1000 : NaN, mode: f[2] || '', raw: lines[i] });
  }
  const now = rows[rows.length - 1]?.t || Math.floor(Date.now() / 1000);
  const rangeSec = { '1h': 3600, '6h': 21600, '24h': 86400, all: 0 }[S.chartRange] || 0;
  const filtered = (rangeSec ? rows.filter(r => r.t >= now - rangeSec) : rows).slice(-600);
  S.chartRows = filtered;
  const metric = S.chartMetric || 'temp';
  const cfg = { temp: ['temp', '°C'], cap: ['cap', '%'], freq: ['freq', ' MHz'] }[metric];
  if (metric === 'all') {
    const series = [['temp', '温度', 1], ['cap', '电量', 0.65], ['freq', '频率', 0.35]];
    box.innerHTML = chartSvgMulti(filtered, series);
    if (hint) hint.textContent = `最近 ${filtered.length} 条样本 · 三条曲线按各自量程归一化（温度/电量/平均频率）`;
    return;
  }
  const pts = filtered.map(r => ({ t: r.t, v: r[cfg[0]] })).filter(p => isFinite(p.v));
  box.innerHTML = chartSvg(pts, cfg[1]);
  if (hint) {
    const vals = pts.map(p => p.v); const last = vals[vals.length - 1];
    const avg = vals.reduce((a, b) => a + b, 0) / vals.length;
    const modes = [...new Set(filtered.map(r => MID[r.mode]?.name).filter(Boolean))];
    hint.textContent = last ? `最近 ${pts.length} 条 · 最新 ${last.toFixed(1)}${cfg[1]} · 平均 ${avg.toFixed(1)} · 最低 ${Math.min(...vals).toFixed(1)} · 最高 ${Math.max(...vals).toFixed(1)}${modes.length ? ' · 档位：' + modes.join('/') : ''}` : '当前指标暂无有效数据';
  }
}
function chartSvgMulti(rows, series) {
  const W = 600, H = 150, L = 42, R = 12, T = 12, B = 22;
  const valid = rows.filter(r => isFinite(r.temp) && isFinite(r.cap) && isFinite(r.freq));
  if (valid.length < 2) return '<div class="hint">样本不足（至少需要 2 条）</div>';
  const px = i => L + (i / (valid.length - 1)) * (W - L - R);
  const py = (v, mn, mx) => T + (1 - (v - mn) / (mx - mn || 1)) * (H - T - B);
  const lines = series.map(([key, name, op]) => {
    const vals = valid.map(r => r[key]);
    let mn = Math.min(...vals), mx = Math.max(...vals); if (mn === mx) { mn -= 1; mx += 1; }
    const pts = valid.map((r, i) => `${px(i).toFixed(1)},${py(r[key], mn, mx).toFixed(1)}`).join(' ');
    return `<polyline points="${pts}" fill="none" stroke="currentColor" stroke-opacity="${op}" stroke-width="2" stroke-linejoin="round"/>`;
  }).join('');
  const hm = t => { const d = new Date(t * 1000); return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`; };
  return `<svg viewBox="0 0 ${W} ${H}" width="100%" height="150" role="img" aria-label="采样曲线">${lines}
    <text x="${L}" y="${H - 5}" font-size="10" fill="currentColor" fill-opacity=".6">${hm(valid[0].t)}</text>
    <text x="${W - R}" y="${H - 5}" text-anchor="end" font-size="10" fill="currentColor" fill-opacity=".6">${hm(valid[valid.length - 1].t)}</text></svg>`;
}

/* ───────── 配置校验与差异 ───────── */
async function showConfigCheck() {
  const cur = S.ini;
  let defText = '';
  try { defText = await api.defaultConfig(); } catch { /* ignore */ }
  const def = defText ? new Ini(defText) : null;
  let schemaText = ''; try { schemaText = await api.schema(); } catch { /* ignore */ }
  const schema = {};
  String(schemaText || '').split('\n').forEach(ln => {
    if (!ln || ln.startsWith('#')) return;
    const f = ln.split('\t'); if (f.length >= 5) schema[f[0] + '/' + f[1]] = { type: f[2], min: +f[3], max: +f[4] };
  });
  const issues = [], diffs = [];
  if (Object.keys(schema).length) {
    cur.order.forEach(id => {
      const sc = schema[id]; const e = cur.map[id];
      if (!sc) { issues.push(`未知键：[${e.sec}] ${e.key} = ${e.v}`); return; }
      if (sc.type === 'num' || sc.type === 'float') {
        const n = +e.v;
        if (e.v !== '' && (!isFinite(n) || n < sc.min || n > sc.max)) issues.push(`数值越界/非法：[${e.sec}] ${e.key} = ${e.v}（允许 ${sc.min}..${sc.max}）`);
      } else if (sc.type === 'bool') {
        if (!/^(true|false|1|0|on|off|yes|no)$/i.test(e.v.trim())) issues.push(`布尔值非法：[${e.sec}] ${e.key} = ${e.v}`);
      }
    });
  } else if (def) {
    cur.order.forEach(id => { if (!def.map[id]) issues.push(`非默认/未知键：[${cur.map[id].sec}] ${cur.map[id].key} = ${cur.map[id].v}`); });
  }
  if (def) {
    def.order.forEach(id => {
      const de = def.map[id], ce = cur.map[id];
      if (!ce) diffs.push(`缺失键：[${de.sec}] ${de.key}（默认 ${de.v}）`);
      else if (ce.v !== de.v) diffs.push(`已修改：[${ce.sec}] ${ce.key}：${de.v} → ${ce.v}`);
    });
  } else {
    issues.push('未找到 config.default.ini，无法对比默认模板');
  }
  [['function', 'DisableQcomGpu'], ['Other', 'AdjQcomBus_dcvs'], ['function', 'GpuBoost']].forEach(([sec, key]) => {
    if (!cur.has(sec, key)) return;
    const v = String(cur.get(sec, key)).trim().toLowerCase();
    if (v === 'true' || v === '1' || v === 'on' || v === 'yes') issues.push(`旧版 GPU 开关未关闭（建议设为 false）：[${sec}] ${key} = ${cur.get(sec, key)}`);
  });
  if (Array.isArray(MODES)) {
    MODES.forEach(m => {
      const g = cur.get(m.id, 'scaling_governor');
      if (g) S.clusters.forEach(c => {
        if (c.govs && c.govs.length && !c.govs.includes(g)) issues.push(`${MID[m.id]?.name || m.id} 调速器 ${g} 在 policy${c.policy} 不可用（可用：${c.govs.join('/')}）`);
      });
      S.clusters.forEach(c => {
        const f = +cur.get(m.id, c.key + 'CoreMaxFreq', 0);
        if (f > 0 && c.freqs && c.freqs.length && !c.freqs.includes(f)) issues.push(`${MID[m.id]?.name || m.id} ${c.name} 上限 ${f} 不在本机 OPP`);
      });
      ['UclampTopAppMin', 'UclampTopAppMax', 'UclampForeGroundMin', 'UclampForeGroundMax', 'UclampBackGroundMin', 'UclampBackGroundMax'].forEach(k => {
        if (!cur.has(m.id, k)) return;
        const v = +cur.get(m.id, k);
        if (!isFinite(v) || v < 0 || v > 100) issues.push(`${MID[m.id]?.name || m.id} ${k}=${cur.get(m.id, k)} 超出 0-100`);
      });
    });
  }
  const ioSched = cur.get('IO_Settings', 'Scheduler');
  if (ioSched && S.info.ios && S.info.ios.length && !S.info.ios.includes(ioSched)) issues.push(`I/O 调度器 ${ioSched} 本机不可用（可用：${S.info.ios.join('/')}）`);
  const idleGov = cur.get('CpuIdle', 'current_governor');
  if (idleGov && S.info.idle && S.info.idle.length && !S.info.idle.includes(idleGov)) issues.push(`CPUIdle 调速器 ${idleGov} 本机不可用（可用：${S.info.idle.join('/')}）`);
  const list = (arr) => arr.length ? `<ul style="margin:6px 0 0;padding-left:18px;font-size:13px;line-height:1.6">${arr.slice(0, 40).map(x => `<li>${esc(x)}</li>`).join('')}${arr.length > 40 ? `<li>… 共 ${arr.length} 项</li>` : ''}</ul>` : '<div class="hint">无</div>';
  const body = `<div style="font-size:13px;line-height:1.6"><b>异常/不支持项（${issues.length}）</b>${list(issues)}<div style="margin-top:10px"><b>与默认模板差异（${diffs.length}）</b>${list(diffs)}</div></div>`;
  await dialog({ title: '配置校验与差异', body, acts: [{ t: '关闭', v: null }] });
}

/* ───────── 导航与分发 ───────── */
const NAV = [['home', '调度', 'cpu'], ['tune', '调校', 'tune'], ['log', '日志', 'doc'], ['set', '设置', 'gear']];
function renderNav() {
  const nav = $('#nav');
  const existing = $$('[data-nav]', nav);
  if (existing.length === NAV.length) {
    // 就地更新 class，保留药丸过渡动画
    existing.forEach((btn, i) => {
      const [id] = NAV[i];
      const on = S.page === id;
      btn.classList.toggle('on', on);
      btn.setAttribute('aria-selected', on);
    });
  } else {
    nav.innerHTML = NAV.map(([id, n, i]) => `<button class="${S.page === id ? 'on' : ''}" data-nav="${id}" role="tab" aria-selected="${S.page === id}"><span class="pill">${ic(i)}</span>${n}${id === 'tune' ? '<i class="badge" hidden></i>' : ''}</button>`).join('');
  }
  renderDirty();
}
function showPage(id) {
  S.page = id; NAV.forEach(([k]) => { $('#page-' + k).hidden = k !== id; });
  renderNav(); $('#main').scrollTop = 0;
  ({ home: () => { renderHome(); pollLive(); }, tune: renderTune, log: () => loadLog(true), set: () => { renderSet(); refreshExtras().then(() => { if (S.page === 'set') renderSet(); }); } })[id]();
}
function rerenderAll() { renderHome(); renderTune(); renderLog(); renderSet(); paintConn(); }
async function refreshExtras() { try { S.extras = parseExtras(await api.extras()); } catch { /* 忽略读取失败，保持旧值 */ } try { const t = await api.daemonStatus(); S.dstatus = t ? JSON.parse(t) : null; } catch { S.dstatus = null; } }
async function loadConfig() {
  const text = await api.readConfig(); if (!text) throw new Error('config');
  S.iniText = text; S.ini = new Ini(text); buildContext();
}
async function doAct(a, el) {
  switch (a) {
    case 'save': return save();
    case 'discard': return discard();
    case 'reload': return boot();
    case 'restart': {
      toast('正在重启守护进程…');
      const result = await api.restart();
      S.running = result.running; paintConn(); rerenderAll();
      return toast(result.running ? '守护进程已启动' :
        `重启失败${result.error ? `：${result.error}` : ''}`);
    }
    case 'refreshlog': return loadLog(true);
    case 'copylog': { const t = (S.logs || []).map(x => `${x.t} ${x.lv} ${x.m}`).join('\n'); try { await navigator.clipboard.writeText(t); } catch { const ta = document.createElement('textarea'); ta.value = t; document.body.append(ta); ta.select(); document.execCommand('copy'); ta.remove(); } return toast('已复制日志'); }
    case 'clearlog': {
      const svc = S.logSrc === 'service';
      if (await confirmD(svc ? '清空服务日志？' : '清空日志？', svc ? '将清空 service.log（含屏幕状态感知与快照记录），此操作无法撤销。' : '将清空 log.txt，此操作无法撤销。', '清空', true)) {
        await api.clearLog(S.logSrc); S.logs = []; renderLog(); toast('日志已清空');
      }
      return;
    }
    case 'togglescreen': {
      const next = !(S.extras ? S.extras.screenEnabled : true);
      const ok = await api.setScreenAware(next);
      if (!ok) return toast('写入 screen_aware.conf 失败');
      await refreshExtras(); rerenderAll();
      return toast(next ? '屏幕状态感知已开启' : '屏幕状态感知已关闭');
    }
    case 'toggletm': {
      const next = !(S.extras ? S.extras.tmEnabled : true);
      const ok = await api.setTelemetry(next);
      if (!ok) return toast('写入 telemetry.conf 失败');
      await refreshExtras(); rerenderAll();
      return toast(next ? '数据采样已开启' : '数据采样已关闭');
    }
    case 'resetmode': {
      let dt = ''; try { dt = await api.defaultConfig(); } catch {}
      if (!dt) return toast('未找到 config.default.ini');
      const def = new Ini(dt); const m = S.edit; let n = 0;
      S.ini.keys(m).forEach(k => { if (def.has(m, k)) { const dv = def.get(m, k); if (S.ini.get(m, k) !== dv) { S.ini.set(m, k, dv); n++; } } });
      renderTune(); return toast(n ? `已恢复本档 ${n} 项默认值（尚未保存）` : '本档已是默认值');
    }
    case 'logauto': S.logAuto = !S.logAuto; renderLog(); return toast(S.logAuto ? '日志自动刷新已开启（3 秒）' : '日志自动刷新已关闭');
    case 'exportlog': {
      const n = await api.exportLog(S.logSrc);
      return toast(n ? '日志已导出：' + n : '导出日志失败');
    }
    case 'exportcfg': {
      const n = await api.exportConfig();
      return toast(n ? '配置已导出：' + n : '导出配置失败');
    }
    case 'delbak': {
      const l = (await api.backups()).filter(x => /^config\.ini\.(bak\.|last)/.test(x));
      if (!l.length) return toast('没有可删除的备份');
      const v = await dialog({ title: '删除旧备份', body: l.slice(0, 12).map(n => `<button class="opt press" data-pick="${esc(n)}">${ic('trash')}<span>${esc(n)}</span></button>`).join(''), acts: [{ t: '取消', v: null }] });
      if (v) { const ok = await api.deleteBackup(v); return toast(ok ? '已删除 ' + v : '删除失败'); }
      return;
    }
    case 'cfgcheck': { await showConfigCheck(); return; }
    case 'snapview': {
      const out = await api.snapshotStatus();
      await dialog({ title: '接管前快照', body: `<pre style="white-space:pre-wrap;word-break:break-all;font-size:12px;line-height:1.6;margin:0">${esc(out || '无输出')}</pre>`, acts: [{ t: '关闭', v: null }] });
      return;
    }
    case 'snaprestore': {
      if (!(await confirmD('手动还原接管前快照？', '将把本次开机快照中的 sysfs 原始值写回；若守护进程仍在运行，部分参数会被重新应用。建议仅在排查或卸载前使用。', '还原', true))) return;
      const r = await api.snapshotRestore();
      await refreshExtras(); pollLive();
      await dialog({ title: r.ok ? '还原完成' : '还原存在失败项', body: `<pre style="white-space:pre-wrap;word-break:break-all;font-size:12px;line-height:1.6;margin:0">${esc(r.out || '无输出')}</pre>`, acts: [{ t: '关闭', v: null }] });
      return;
    }
    case 'diag': {
      const p = await api.diag();
      return toast(p ? '诊断包已导出：' + p : '导出失败（请检查存储空间/权限）');
    }
    case 'togglesys': {
      const next = !(S.extras ? S.extras.sysTuneEnabled : true);
      const ok = await api.setSysTune(next);
      if (!ok) return toast('写入 sys_tune.conf 失败');
      await refreshExtras(); rerenderAll();
      return toast(next ? '系统参数补全已开启（下次切档/开机生效）' : '系统参数补全已关闭（已写入值保留到重启/快照还原）');
    }
    case 'backup': { const n = await api.backup(); return toast(n ? '已备份：' + n.replace('config.ini.', '') : '备份失败'); }
    case 'restore': {
      const l = await api.backups(); if (!l.length) return toast('没有可用的备份');
      const v = await dialog({ title: '从备份恢复', body: l.slice(0, 6).map(n => `<button class="opt press" data-pick="${esc(n)}">${ic('history')}<span>${n === 'config.ini.last' ? '上次保存前的版本' : esc(n.replace('config.ini.bak.', ''))}</span></button>`).join(''), acts: [{ t: '取消', v: null }] });
      if (v && await api.restore(v)) {
        await loadConfig();
        const result = await api.restart();
        S.running = result.running; rerenderAll();
        toast(result.running ? '已恢复并应用' :
          `配置已恢复，但守护进程重启失败${result.error ? `：${result.error}` : ''}`);
      } else if (v) toast('恢复失败');
      return;
    }
    case 'restoreDefault': if (await confirmD('恢复出厂配置？', '将用模块为本机生成的默认档位覆盖当前配置（当前配置会保存为“上次保存前的版本”）。', '恢复', true)) {
      await api.backup();
      if (await api.restoreDefault()) {
        await loadConfig();
        const result = await api.restart();
        S.running = result.running; rerenderAll(); applyTheme();
        toast(result.running ? '已恢复出厂配置并应用' :
          `配置已恢复，但守护进程重启失败${result.error ? `：${result.error}` : ''}`);
      } else toast('恢复失败');
    }
    return;
  }
}
document.addEventListener('click', e => {
  const t = e.target.closest('[data-nav],[data-acc],[data-tab],[data-edit],[data-act],[data-lv],[data-logsrc],[data-logmod],[data-theme],[data-seed],[data-pref],[data-chart],[data-range],[data-chartexp],[data-t="sw"],[data-t="core"],[data-t="pick"],[data-t="sliderpick"],[data-t="numpick"]');
  if (!t) return; const d = t.dataset;
  if (d.nav) showPage(d.nav);
  else if (d.acc) { S.open[d.acc] = !S.open[d.acc]; const c = t.closest('.card'); c.classList.toggle('open', S.open[d.acc]); t.setAttribute('aria-expanded', S.open[d.acc]); }
  else if (d.tab) { S.tab = d.tab; renderTune(); }
  else if (d.edit) { S.edit = d.edit; renderTune(); }
  else if (d.chart) { S.chartMetric = d.chart; renderHome(); }
  else if (d.range) { S.chartRange = d.range; renderHome(); }
  else if (d.chartexp) {
    const rows = S.chartRows || [];
    let blob, name;
    if (d.chartexp === 'csv') { blob = new Blob(['time,epoch,mode,capacity,battery_temp,status,p0,p1,p2,p3,p4,p5,p6,p7,top_uclamp_min,top_uclamp_max\n' + rows.map(r => r.raw).join('\n')], { type: 'text/csv' }); name = 'gcts-telemetry.csv'; }
    else { const svg = $('#tmchart svg'); if (!svg) return toast('暂无图表可导出'); blob = new Blob([svg.outerHTML], { type: 'image/svg+xml' }); name = 'gcts-chart.svg'; }
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = name; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 3000); return toast('已导出 ' + name);
  }
  else if (d.logmod) { S.logMod = d.logmod; renderLog(); }
  else if (d.act) doAct(d.act, t);
  else if (d.lv) { S.logLv = d.lv; renderLog(); }
  else if (d.logsrc) { if (S.logSrc !== d.logsrc) { S.logSrc = d.logsrc; S.logs = null; S.logRaw = null; S.logLv = 'ALL'; S.logMod = 'ALL'; renderLog(); loadLog(true); } }
  else if (d.theme) { prefs.theme = d.theme; savePrefs(); applyTheme(); renderSet(); }
  else if (d.seed) { prefs.seed = +d.seed; prefs.seedMode = false; savePrefs(); applyTheme(); renderSet(); }
  else if (d.pref) { prefs[d.pref] = !prefs[d.pref]; savePrefs(); applyTheme(); renderSet(); }
  else if (d.t === 'sw') { const on = t.getAttribute('aria-checked') !== 'true'; t.setAttribute('aria-checked', on); setVal(d.s, d.k, on ? d.on : d.off, t); }
  else if (d.t === 'core') toggleCore(t);
  else if (d.t === 'sliderpick') openSliderPicker(d, t.getAttribute('aria-label').replace(/，点击选择$/, ''));
  else if (d.t === 'numpick') openNumberPicker(d, t.getAttribute('aria-label'));
  else if (d.t === 'pick') {
    const opts = (d.opts || '').split('\u001f').filter(Boolean);
    const lbl = t.getAttribute('aria-label') || '选择';
    openPicker(d.s, d.k, lbl, opts);
  }
});
document.addEventListener('input', e => {
  if (e.target.id === 'q') { S.logQ = e.target.value; S.keepFocus = true; renderLog(); S.keepFocus = false; }
  if (e.target.id === 'tuneq') {
    S.tuneQ = e.target.value; const q = S.tuneQ.trim().toLowerCase();
    $$('#page-tune .fld').forEach(el => { el.style.display = !q || el.textContent.toLowerCase().includes(q) ? '' : 'none'; });
  }
});
$('#main').addEventListener('scroll', e => $('#appbar').classList.toggle('scrolled', e.target.scrollTop > 4), { passive: true });
document.addEventListener('visibilitychange', () => { if (!document.hidden) pollLive(); });
addEventListener('beforeunload', e => { if (dirtyN()) { e.preventDefault(); e.returnValue = ''; } });

/* ───────── 启动 ───────── */
const loadScript = src => new Promise((ok, no) => { const s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = no; document.head.append(s); });
async function boot() {
  S.ready = false; S.error = null; applyTheme(); renderNav(); renderHome();
  if (!window.ksu) { S.demo = true; try { await loadScript('demo.js?v=20261084'); api = window.__demoApi; } catch {} }
  try {
    S.info = parseInfo(await api.info());
    if (!Object.keys(S.info.pol).length) throw Object.assign(new Error('pol'), { d: '读取不到 CPU 频率信息，请确认已授予 root 权限。' });
    await loadConfig();
    const L = parseLive(await api.live()); S.live = L; S.running = !!L.pid;
    await refreshExtras();
    S.mode = MID[L.mode] ? L.mode : 'balance'; S.edit = S.mode; S.ready = true;
  } catch (e) {
    S.error = { t: '无法读取模块配置', d: e.d || `未找到 ${SD}/config.ini。请确认模块已启用并重启一次手机，或重新刷入模块。` };
    S.ready = true;
  }
  applyTheme(); rerenderAll(); renderNav();
}
boot();
setInterval(pollLive, 5000);
setInterval(() => { if (S.logAuto && S.page === 'log' && S.ready && !S.error && !(document.activeElement && document.activeElement.id === 'q')) loadLog(false); }, 3000);
})();
