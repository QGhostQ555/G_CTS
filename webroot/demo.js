/* 演示后端：仅在非 KernelSU 环境（桌面浏览器预览）自动加载，真机不会用到 */
(() => {
const INI0 = "[meta]\r\nname = \"骁龙8Gen2\"\r\nauthor = \"Ghost\"\r\nconfigVersion = 17\r\nloglevel = \"INFO\"\r\n\r\n[function]\r\nAffintySetter = true\r\nCpuIdleScaling_Governor = true\r\nEasScheduler = true\r\ncpuset = true\r\nLoadBalancing = true\r\nAdjIOScheduler = true\r\nLaunchBoost = false\r\n\r\n[LaunchBoost]\r\nBoostRateMs = 1000\r\nFreqMulti = 1.25\r\nUclampTopAppBoostMin = 25\r\n\r\n[CoreAllocation]\r\nsparePlan = false\r\ncpusetCore = \"3-7\"\r\ncpuctlUclampBoostMin = \"0\"\r\ncpuctlUclampBoostMax = \"80\"\r\n\r\n[CoreFramework]\r\nSmallCorePath = 0\r\nMediumCorePath = 3\r\nBigCorePath = 5\r\nSuperBigCorePath = 7\r\n\r\n[IO_Settings]\r\nScheduler = \"none\"\r\nIO_optimization = true\r\n\r\n[Other]\r\n\r\n[EasSchedulerValue]\r\nsched_min_granularity_ns = \"2000000\"\r\nsched_nr_migrate = \"32\"\r\nsched_wakeup_granularity_ns = \"1500000\"\r\nsched_schedstats = \"0\"\r\n\r\n[ParamSchedPath] \r\nParamSchedPath1 = \"up_rate_limit_us\"\r\nParamSchedPath2 = \"down_rate_limit_us\"\r\nParamSchedPath3 = \"hispeed_load\"\r\nParamSchedPath4 = \"pl\"\r\nParamSchedPath5 = \"\"\r\nParamSchedPath6 = \"\"\r\nParamSchedPath7 = \"\"\r\nParamSchedPath8 = \"\"\r\nParamSchedPath9 = \"\"\r\nParamSchedPath10 = \"\"\r\nParamSchedPath11 = \"\"\r\nParamSchedPath12 = \"\"\r\n\r\n[CpuIdle]\r\ncurrent_governor = \"qcom-cpu-lpm\"\r\n\r\n[Cpuset]\r\ntop_app = \"0-7\"\r\nforeground = \"0-6\"\r\nrestricted = \"0-2\"\r\nsystem_background = \"0-3\"\r\nbackground = \"0-2\"\r\n\r\n[powersave]\r\nscaling_governor = \"walt\"\r\nUclampTopAppMin = \"0\"\r\nUclampTopAppMax = \"90\"\r\nUclampTopApplatency_sensitive = \"0\"\r\nUclampForeGroundMin = \"0\"\r\nUclampForeGroundMax = \"50\"\r\nUclampBackGroundMin = \"0\"\r\nUclampBackGroundMax = \"15\"\r\nSmallCoreMinFreq = 0\r\nMediumCoreMinFreq = 0\r\nBigCoreMinFreq = 0\r\nSuperBigCoreMinFreq = 0\r\nSmallCoreMaxFreq = 1351000\r\nMediumCoreMaxFreq = 1542000\r\nBigCoreMaxFreq = 1542000\r\nSuperBigCoreMaxFreq = 1562000\r\nufsClkGate = true\r\nNetWorkOpt = false\r\nParamSched1 = 1500\r\nParamSched2 = 1000\r\nParamSched3 = 92\r\nParamSched4 = 0\r\nParamSched5 = 0\r\nParamSched6 = 0\r\nParamSched7 = 0\r\nParamSched8 = 0\r\nParamSched9 = 0\r\nParamSched10 = 0\r\nParamSched11 = 0\r\nParamSched12 = 0\r\n\r\n[balance]\r\nscaling_governor = \"walt\"\r\nUclampTopAppMin = \"25\"\r\nUclampTopAppMax = \"100\"\r\nUclampTopApplatency_sensitive = \"1\"\r\nUclampForeGroundMin = \"0\"\r\nUclampForeGroundMax = \"55\"\r\nUclampBackGroundMin = \"0\"\r\nUclampBackGroundMax = \"25\"\r\nSmallCoreMinFreq = 0\r\nMediumCoreMinFreq = 0\r\nBigCoreMinFreq = 0\r\nSuperBigCoreMinFreq = 0\r\nSmallCoreMaxFreq = 1794000\r\nMediumCoreMaxFreq = 2046000\r\nBigCoreMaxFreq = 2046000\r\nSuperBigCoreMaxFreq = 1721000\r\nufsClkGate = true\r\nNetWorkOpt = false\r\nParamSched1 = 500\r\nParamSched2 = 3000\r\nParamSched3 = 86\r\nParamSched4 = 1\r\nParamSched5 = 0\r\nParamSched6 = 0\r\nParamSched7 = 0\r\nParamSched8 = 0\r\nParamSched9 = 0\r\nParamSched10 = 0\r\nParamSched11 = 0\r\nParamSched12 = 0\r\n\r\n[performance]\r\nscaling_governor = \"walt\"\r\nUclampTopAppMin = \"35\"\r\nUclampTopAppMax = \"100\"\r\nUclampTopApplatency_sensitive = \"1\"\r\nUclampForeGroundMin = \"0\"\r\nUclampForeGroundMax = \"80\"\r\nUclampBackGroundMin = \"0\"\r\nUclampBackGroundMax = \"35\"\r\nSmallCoreMinFreq = 0\r\nMediumCoreMinFreq = 0\r\nBigCoreMinFreq = 0\r\nSuperBigCoreMinFreq = 0\r\nSmallCoreMaxFreq = 2016000\r\nMediumCoreMaxFreq = 2327000\r\nBigCoreMaxFreq = 2327000\r\nSuperBigCoreMaxFreq = 2167000\r\nufsClkGate = false\r\nNetWorkOpt = false\r\nParamSched1 = 0\r\nParamSched2 = 6000\r\nParamSched3 = 76\r\nParamSched4 = 1\r\nParamSched5 = 0\r\nParamSched6 = 0\r\nParamSched7 = 0\r\nParamSched8 = 0\r\nParamSched9 = 0\r\nParamSched10 = 0\r\nParamSched11 = 0\r\nParamSched12 = 0\r\n\r\n[fast]\r\nscaling_governor = \"walt\"\r\nUclampTopAppMin = \"100\"\r\nUclampTopAppMax = \"100\"\r\nUclampTopApplatency_sensitive = \"1\"\r\nUclampForeGroundMin = \"0\"\r\nUclampForeGroundMax = \"100\"\r\nUclampBackGroundMin = \"0\"\r\nUclampBackGroundMax = \"100\"\r\nSmallCoreMinFreq = 0\r\nMediumCoreMinFreq = 0\r\nBigCoreMinFreq = 0\r\nSuperBigCoreMinFreq = 0\r\nSmallCoreMaxFreq = 2016000\r\nMediumCoreMaxFreq = 2803200\r\nBigCoreMaxFreq = 2803200\r\nSuperBigCoreMaxFreq = 3187200\r\nufsClkGate = false\r\nNetWorkOpt = true\r\nParamSched1 = 0\r\nParamSched2 = 12000\r\nParamSched3 = 66\r\nParamSched4 = 1\r\nParamSched5 = 0\r\nParamSched6 = 0\r\nParamSched7 = 0\r\nParamSched8 = 0\r\nParamSched9 = 0\r\nParamSched10 = 0\r\nParamSched11 = 0\r\nParamSched12 = 0";
let ini = INI0, mode = 'balance', log = '', baks = ['config.ini.bak.20261028-211530', 'config.ini.bak.20261020-093012'], running = true, t0 = Date.now(), screenOn = true, tmOn = true, serviceLog = '';
const OPP = {
  0: '307200 441600 556800 672000 787200 902400 1017600 1113600 1228800 1344000 1459200 1555200 1670400 1785600 1900800 2016000',
  3: '499200 614400 729600 844800 960000 1075200 1209600 1324800 1440000 1555200 1670400 1785600 1900800 1996800 2112000 2227200 2342400 2457600 2572800 2688000 2803200',
  5: '499200 614400 729600 844800 960000 1075200 1209600 1324800 1440000 1555200 1670400 1785600 1900800 1996800 2112000 2227200 2342400 2457600 2572800 2688000 2803200',
  7: '595200 729600 864000 998400 1132800 1267200 1401600 1536000 1670400 1785600 1900800 2035200 2169600 2304000 2438400 2572800 2707200 2841600 2976000 3072000 3187200',
};
const CPUS = { 0: '0 1 2', 3: '3 4', 5: '5 6', 7: '7' };
const wait = ms => new Promise(r => setTimeout(r, ms));
const cap = (p) => { const name = { 0: 'Small', 3: 'Medium', 5: 'Big', 7: 'SuperBig' }[p]; const m = ini.replace(/\r/g, '').split('[' + mode + ']')[1].split('\n[')[0].match(new RegExp('^' + name + 'CoreMaxFreq = (\\d+)', 'm')); return m ? +m[1] : 0; };
const seedLog = () => { const t = n => new Date(Date.now() - n * 1000).toISOString().slice(0, 19).replace('T', ' ');
  log = [`[${t(300)}] INFO: G_CTS 守护进程启动`, `[${t(299)}] INFO: 读取配置 骁龙8Gen2 (configVersion 17)`, `[${t(299)}] DEBUG: policy0/3/5/7 已识别`,
  `[${t(290)}] INFO: 模式切换 → balance`, `[${t(120)}] WARNING: policy5 walt/up_rate_limit_us 写入失败，已跳过`, `[${t(60)}] INFO: 模式切换 → performance`, `[${t(5)}] ERROR: UclampTopApplatency_sensitive 节点不存在`].join('\n');
  serviceLog = [`[${t(300)}] 屏幕状态感知已启动（pid 4242）`, `[${t(299)}] snapshot: 已保存接管前原始状态（24 项）→ /sdcard/Android/MW_CpuSpeedController/snapshot/sysfs.snap`, `[${t(120)}] [screen] 息屏：balance → powersave（已记录原档位）`, `[${t(60)}] [screen] 亮屏：powersave → balance（恢复息屏前档位）`].join('\n'); };
seedLog();
window.__demoApi = {
  async info() { await wait(250); return ['PROP|POCO F6 Pro|23113RKC6C|SM8550|kalama|15|5.15.153-android13-8',
    'MOD|v6.1.42-Ghost|SDM8G2|20261083', ...Object.keys(OPP).map(p => `POL|${p}|${CPUS[p]}|${OPP[p].split(' ').pop()}|${OPP[p]}|walt schedutil performance powersave`),
    'IOS|none mq-deadline [kyber] bfq', 'IOCAP|4|1|1|4',
    'IDLE|ladder menu qcom-cpu-lpm|qcom-cpu-lpm|1'].join('\n'); },
  async live() { await wait(60); const s = (Date.now() - t0) / 1000;
    const rows = Object.keys(OPP).map((p, i) => { const top = +OPP[p].split(' ').pop(), mx = cap(+p) || top; const w = 0.35 + 0.3 * Math.sin(s / (1.3 + i * .4) + i); return `L|${p}|${Math.round(Math.min(mx, top * Math.max(.18, w)) / 100) * 100}|${mx}|walt`; });
    return [...rows, 'M|' + mode, 'B|78|361|Discharging', 'D|' + (running ? '4242' : ''), 'SC|' + (screenOn ? '2' : '1') + '|'].join('\n'); },
  async readConfig() {
    await wait(150);
    return ini;
  },
  async writeConfig(t) { await wait(300); ini = t; return true; },
  async readLog(src) { return src === 'service' ? serviceLog : log; }, async clearLog(src) { if (src === 'service') serviceLog = ''; else log = ''; return true; },
  async backup() { const n = 'config.ini.bak.20261029-120000'; baks.unshift(n); return n; },
  async backups() { return ['config.ini.last', ...baks]; },
  async restore() { await wait(200); return true; }, async restoreDefault() { ini = INI0; return true; },
  async restart() { await wait(500); running = true; return { running: true, error: '' }; },
  async extras() { return `SA|${screenOn ? 1 : 0}|1|on|\nSNAP|1|24|${Math.floor(t0 / 1000)}|demo-boot\nST|1|balance|${Math.floor(t0/1000)}\nPC|1|${mode}|1\nDI|prebuilt|1\nTM|${tmOn ? 1 : 0}|1|12|2048|${new Date(t0).toISOString().slice(0,19)}`; },
  async telemetryCsv() {
    const rows = ['time,epoch,mode,capacity,battery_temp,status,p0,p1,p2,p3,p4,p5,p6,p7,top_uclamp_min,top_uclamp_max'];
    for (let i = 12; i >= 0; i--) {
      const t = Math.floor(Date.now() / 1000) - i * 60;
      const temp = 360 + Math.round(Math.sin(i / 2) * 15);
      const cap = 78 - Math.round(i / 5);
      rows.push(`"${new Date(t * 1000).toISOString().slice(0,19)}","${t}","${mode}","${cap}","${temp}","Discharging","1200000/1351000/walt","1400000/1542000/walt","1300000/1542000/walt","600000/1562000/walt","","","","","0","80"`);
    }
    return rows.join('\n');
  },
  async defaultConfig() { return INI0; },
  async snapshotStatus() { return 'snapshot: 存在（24 项）\n/sdcard/Android/MW_CpuSpeedController/snapshot/sysfs.snap\nboot_id=demo-boot\ntaken_at=' + Math.floor(t0/1000); },
  async snapshotRestore() { return { ok: true, out: 'snapshot: 原始状态还原完成 ok=24 skip=0 warn=0 fail=0' }; },
  async diag() { return '/sdcard/Android/MW_CpuSpeedController/diag-demo.tar.gz'; },
  async setSysTune() { return true; },
  async setDaemonImpl() { return true; },
  async schema() { return ''; },
  async daemonStatus() { return JSON.stringify({ impl: 'rust', version: '0.2.0', mode, last_apply: Math.floor(t0/1000), warnings: 0, last_error: '', clusters: [] }); },
  async exportConfig() { return 'config-export-demo.ini'; },
  async exportLog() { return 'log-export-demo.log'; },
  async deleteBackup() { return true; },
  async setScreenAware(on) { screenOn = !!on; return true; },
  async setTelemetry(on) { tmOn = !!on; return true; }
};
})();
