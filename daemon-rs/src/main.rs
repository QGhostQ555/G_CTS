//! G_CTS Rust 调度守护进程（v0.2.0）
//! 兼容 config.ini/config.txt 全部现有键；新增：可配置 CFS/EEVDF、LaunchBoost 可配置（top-app/touch/unlock）、
//! daemon.status JSON、affinity.conf 白名单、schema.tsv 配置校验、netlink proc connector 事件驱动。

use std::collections::{HashMap, HashSet};
use std::ffi::CString;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::time::{Duration, Instant, UNIX_EPOCH};

const DEFAULT_SD: &str = "/sdcard/Android/MW_CpuSpeedController";
const VERSION: &str = "0.2.1";
const MODES: [&str; 4] = ["powersave", "balance", "performance", "fast"];
const CLUSTERS: [(&str, &str); 4] = [
    ("Small", "SmallCorePath"), ("Medium", "MediumCorePath"),
    ("Big", "BigCorePath"), ("SuperBig", "SuperBigCorePath"),
];
const SCHEMA_TSV: &str = include_str!("../../schema.tsv");
const DEFAULT_AFFINITY: &str = "# G_CTS AffintySetter 白名单（每行一个线程名前缀，支持逗号分隔；* 结尾表示前缀）\nkswapd\nkcompactd\nlogd\nmagiskd\nzygiskd\ninit\nsensors\nandroid.hardware.sensors\n";

#[derive(Clone, Debug, Default)]
struct Ini { map: HashMap<(String, String), String>, raw: String }
impl Ini {
    fn parse(text: &str) -> Self {
        let mut map = HashMap::new();
        let mut sec = String::new();
        for line in text.lines() {
            let line = line.trim_start_matches('\u{feff}').trim();
            if line.is_empty() || line.starts_with('#') || line.starts_with(';') { continue; }
            if let Some(rest) = line.strip_prefix('[') {
                if let Some(end) = rest.find(']') { sec = rest[..end].trim().to_string(); }
                continue;
            }
            if let Some(eq) = line.find('=') {
                let key = line[..eq].trim();
                if key.is_empty() || sec.is_empty() { continue; }
                let mut val = line[eq + 1..].trim().to_string();
                if val.len() >= 2 && ((val.starts_with('"') && val.ends_with('"')) || (val.starts_with('\'') && val.ends_with('\''))) {
                    val = val[1..val.len() - 1].to_string();
                }
                map.insert((sec.clone(), key.to_string()), val);
            }
        }
        Ini { map, raw: text.to_string() }
    }
    fn get(&self, sec: &str, key: &str) -> Option<&str> { self.map.get(&(sec.to_string(), key.to_string())).map(|s| s.as_str()) }
    fn get_or(&self, sec: &str, key: &str, default: &str) -> String { self.get(sec, key).unwrap_or(default).to_string() }
    fn get_bool(&self, sec: &str, key: &str, default: bool) -> bool {
        match self.get(sec, key) {
            Some(v) => matches!(v.trim().to_ascii_lowercase().as_str(), "true" | "1" | "on" | "yes"),
            None => default,
        }
    }
    fn get_i64(&self, sec: &str, key: &str, default: i64) -> i64 { self.get(sec, key).and_then(|v| v.trim().parse::<i64>().ok()).unwrap_or(default) }
    fn get_f64(&self, sec: &str, key: &str, default: f64) -> f64 { self.get(sec, key).and_then(|v| v.trim().parse::<f64>().ok()).unwrap_or(default) }
    fn mode_or_global(&self, mode: &str, global_sec: &str, key: &str, default: &str) -> String {
        if let Some(v) = self.get(mode, key) { if !v.trim().is_empty() { return v.trim().to_string(); } }
        self.get(global_sec, key).unwrap_or(default).trim().to_string()
    }
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Level { Debug = 0, Info = 1, Warn = 2, Error = 3 }
impl Level {
    fn parse(s: &str) -> Level {
        match s.trim().to_ascii_uppercase().as_str() { "DEBUG" => Level::Debug, "WARNING" | "WARN" => Level::Warn, "ERROR" => Level::Error, _ => Level::Info }
    }
    fn as_str(self) -> &'static str { match self { Level::Debug => "DEBUG", Level::Info => "INFO", Level::Warn => "WARNING", Level::Error => "ERROR" } }
}
struct Logger { path: String, level: Level, tz_offset: i64 }

/// 读取本机时区偏移（秒）：执行 date +%z（Android bionic date 读取 persist.sys.timezone），失败回退 0
fn detect_tz_offset() -> i64 {
    for prog in ["date", "/system/bin/date"] {
        if let Ok(out) = std::process::Command::new(prog).arg("+%z").output() {
            let s = String::from_utf8_lossy(&out.stdout);
            let s = s.trim();
            if s.len() == 5 && (s.starts_with('+') || s.starts_with('-')) {
                let sign = if s.starts_with('-') { -1 } else { 1 };
                if let (Ok(hh), Ok(mm)) = (s[1..3].parse::<i64>(), s[3..5].parse::<i64>()) {
                    return sign * (hh * 3600 + mm * 60);
                }
            }
        }
    }
    0
}
fn local_time_string(offset: i64) -> String {
    unsafe {
        let t = libc::time(std::ptr::null_mut()) + offset;
        let mut tm: libc::tm = std::mem::zeroed();
        if libc::gmtime_r(&t, &mut tm).is_null() { return format!("{}", t); }
        format!("{:04}-{:02}-{:02} {:02}:{:02}:{:02}", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec)
    }
}
fn now_secs() -> u64 { std::time::SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }
impl Logger {
    fn log(&self, lvl: Level, msg: &str) {
        if lvl < self.level { return; }
        if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(&self.path) {
            let _ = writeln!(f, "[{}] {}: {}", local_time_string(self.tz_offset), lvl.as_str(), msg);
        }
    }
    fn debug(&self, m: &str) { self.log(Level::Debug, m); }
    fn info(&self, m: &str) { self.log(Level::Info, m); }
    fn warn(&self, m: &str) { self.log(Level::Warn, m); }
}

struct Schema { keys: HashSet<(String, String)>, ranges: HashMap<(String, String), (&'static str, f64, f64)> }
fn load_schema() -> Schema {
    let mut keys = HashSet::new();
    let mut ranges = HashMap::new();
    for line in SCHEMA_TSV.lines() {
        if line.starts_with('#') || line.trim().is_empty() { continue; }
        let f: Vec<&str> = line.split('\t').collect();
        if f.len() < 5 { continue; }
        let k = (f[0].to_string(), f[1].to_string());
        keys.insert(k.clone());
        let typ: &'static str = match f[2] { "num" => "num", "float" => "float", "bool" => "bool", _ => "str" };
        let mn = f[3].parse::<f64>().unwrap_or(f64::MIN);
        let mx = f[4].parse::<f64>().unwrap_or(f64::MAX);
        ranges.insert(k, (typ, mn, mx));
    }
    Schema { keys, ranges }
}
fn json_escape(s: &str) -> String {
    let mut o = String::new();
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""), '\\' => o.push_str("\\\\"), '\n' => o.push_str("\\n"), '\r' => o.push_str("\\r"), '\t' => o.push_str("\\t"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)), c => o.push(c),
        }
    }
    o
}

struct Cluster { name: &'static str, policy: String }
struct BoostState { deadline: Instant, mode: String, caps: Vec<(String, i64)> }
struct Daemon {
    sd: String, sysroot: String, ini: Ini, mode: String, logger: Logger, schema: Schema,
    warnings: Vec<String>, last_apply: u64, last_error: String, boost: Option<BoostState>,
    top_app_last: String, last_boost: Option<Instant>, input_fds: Vec<OwnedFd>,
    backlight: Option<String>, backlight_last: i64, proc_fd: Option<OwnedFd>, affinity_names: Vec<String>,
    soft_skipped: HashSet<String>,
}

impl Daemon {
    fn p(&self, abs: &str) -> String { format!("{}{}", self.sysroot, abs) }
    fn raw_write(path: &str, data: &[u8]) -> std::io::Result<()> {
        let c = CString::new(path).map_err(|_| std::io::Error::new(std::io::ErrorKind::InvalidInput, "NUL"))?;
        let fd = unsafe { libc::open(c.as_ptr(), libc::O_WRONLY | libc::O_CLOEXEC) };
        if fd < 0 { return Err(std::io::Error::last_os_error()); }
        let n = unsafe { libc::write(fd, data.as_ptr() as *const libc::c_void, data.len()) };
        let err = if n < 0 { Some(std::io::Error::last_os_error()) }
            else if (n as usize) < data.len() { Some(std::io::Error::new(std::io::ErrorKind::WriteZero, format!("short write {}/{}", n, data.len()))) }
            else { None };
        unsafe { libc::close(fd); }
        match err { Some(e) => Err(e), None => Ok(()) }
    }
    fn write_node(&mut self, abs: &str, val: &str) -> bool { self.write_node_ex(abs, val, false) }
    /// soft_busy=true 时把 EBUSY 视为内核限制并静默跳过（只记一次 INFO），不计入 last_error/告警；
    /// 典型场景：cpuset 父组存在子 cpuset 占用某个 CPU，写父组 cpus 时内核返回 EBUSY。
    fn write_node_ex(&mut self, abs: &str, val: &str, soft_busy: bool) -> bool {
        let path = self.p(abs);
        if !Path::new(&path).exists() { self.logger.debug(&format!("节点不存在，跳过 {} = {}", abs, val)); return false; }
        // 当前值已等于目标值则无需重复写入
        if let Ok(cur) = fs::read_to_string(&path) {
            if cur.trim() == val.trim() { self.logger.debug(&format!("{} 已是 {}，跳过写入", abs, val)); return true; }
        }
        match Self::raw_write(&path, val.as_bytes()) {
            Ok(()) => { self.logger.debug(&format!("写入 {} = {} 成功", abs, val)); true }
            Err(e) => {
                let old_mode = fs::metadata(&path).ok().map(|m| m.permissions().mode() & 0o7777);
                if matches!(e.raw_os_error(), Some(libc::EACCES) | Some(libc::EPERM) | Some(libc::EROFS)) {
                    if let Ok(cpath) = CString::new(path.as_str()) {
                        if unsafe { libc::chmod(cpath.as_ptr(), 0o644) } == 0 {
                            let retry = Self::raw_write(&path, val.as_bytes());
                            if let Some(old) = old_mode { if old != 0o644 { let _ = unsafe { libc::chmod(cpath.as_ptr(), old as libc::mode_t) }; } }
                            if retry.is_ok() { self.logger.debug(&format!("写入 {} = {} 成功（chmod 回退）", abs, val)); return true; }
                        }
                    }
                }
                if soft_busy && e.raw_os_error() == Some(libc::EBUSY) {
                    let key = format!("{}={}", abs, val);
                    if self.soft_skipped.insert(key) {
                        self.logger.info(&format!("跳过 {} = {}：内核返回 EBUSY（通常为子 cpuset 占用该 CPU），不影响频率与调度", abs, val));
                    } else {
                        self.logger.debug(&format!("跳过 {} = {}：EBUSY", abs, val));
                    }
                    return false;
                }
                let msg = format!("写入失败 {} = {}: {}（errno={:?}）", abs, val, e, e.raw_os_error());
                self.logger.warn(&msg);
                self.last_error = msg;
                false
            }
        }
    }
    fn read_node(&self, abs: &str) -> Option<String> { fs::read_to_string(self.p(abs)).ok().map(|s| s.trim().to_string()) }
    fn clusters(&self) -> Vec<Cluster> {
        let mut out = Vec::new();
        for (name, key) in CLUSTERS {
            if let Some(policy) = self.ini.get("CoreFramework", key) {
                let policy = policy.trim();
                if !policy.is_empty() { out.push(Cluster { name, policy: policy.to_string() }); }
            }
        }
        out
    }
    fn policy_dir(&self, policy: &str) -> String { format!("/sys/devices/system/cpu/cpufreq/policy{}", policy) }
    fn hardware_max(&self, policy: &str) -> i64 {
        let dir = self.p(&self.policy_dir(policy));
        if let Ok(s) = fs::read_to_string(format!("{}/scaling_available_frequencies", dir)) {
            if let Some(max) = s.split_whitespace().filter_map(|x| x.parse::<i64>().ok()).max() { return max; }
        }
        if let Ok(s) = fs::read_to_string(format!("{}/cpuinfo_max_freq", dir)) { if let Ok(v) = s.trim().parse::<i64>() { return v; } }
        0
    }
    fn mode_caps(&self, mode: &str) -> Vec<(String, i64)> {
        let mut out = Vec::new();
        for c in self.clusters() {
            let v = self.ini.get_i64(mode, &format!("{}CoreMaxFreq", c.name), 0);
            if v > 0 { out.push((c.policy.clone(), v)); }
        }
        out
    }

    fn validate_config(&self) -> Vec<String> {
        let mut out = Vec::new();
        for ((sec, key), val) in &self.ini.map {
            if sec == "Other" { continue; }
            let k = (sec.clone(), key.clone());
            if !self.schema.keys.contains(&k) { out.push(format!("未知键：[{}] {} = {}", sec, key, val)); continue; }
            if let Some((typ, mn, mx)) = self.schema.ranges.get(&k) {
                let v = val.trim();
                match *typ {
                    "bool" => { let lv = v.to_ascii_lowercase(); if !matches!(lv.as_str(), "true" | "false" | "1" | "0" | "on" | "off" | "yes" | "no") { out.push(format!("布尔值非法：[{}] {} = {}", sec, key, val)); } }
                    "num" | "float" => {
                        if v.is_empty() { continue; }
                        match v.parse::<f64>() {
                            Ok(n) => if n < *mn || n > *mx { out.push(format!("数值越界：[{}] {} = {}（允许 {}..{}）", sec, key, val, mn, mx)); },
                            Err(_) => out.push(format!("数值非法：[{}] {} = {}", sec, key, val)),
                        }
                    }
                    _ => {}
                }
            }
            if key.ends_with("CoreMaxFreq") && MODES.contains(&sec.as_str()) {
                if let Ok(v) = val.trim().parse::<i64>() {
                    let cname = key.trim_end_matches("CoreMaxFreq");
                    if let Some(c) = self.clusters().into_iter().find(|c| c.name == cname) {
                        let dir = self.p(&self.policy_dir(&c.policy));
                        if let Ok(s) = fs::read_to_string(format!("{}/scaling_available_frequencies", dir)) {
                            let freqs: Vec<i64> = s.split_whitespace().filter_map(|x| x.parse::<i64>().ok()).collect();
                            if !freqs.is_empty() && !freqs.contains(&v) { out.push(format!("频率不在本机 OPP：[{}] {} = {}（policy{}）", sec, key, v, c.policy)); }
                        }
                    }
                }
            }
        }
        out
    }

    fn write_status(&self) {
        let mut s = String::new();
        s.push_str("{\n");
        s.push_str(&format!("  \"impl\": \"rust\",\n  \"version\": \"{}\",\n  \"pid\": {},\n", VERSION, std::process::id()));
        s.push_str(&format!("  \"mode\": \"{}\",\n  \"boost_active\": {},\n  \"last_apply\": {},\n", self.mode, self.boost.is_some(), self.last_apply));
        s.push_str(&format!("  \"last_error\": \"{}\",\n  \"warnings\": {},\n", json_escape(&self.last_error), self.warnings.len()));
        s.push_str("  \"warning_list\": [");
        for (i, w) in self.warnings.iter().take(20).enumerate() { if i > 0 { s.push(','); } s.push_str(&format!("\"{}\"", json_escape(w))); }
        s.push_str("],\n  \"clusters\": [");
        for (i, c) in self.clusters().iter().enumerate() {
            if i > 0 { s.push(','); }
            let dir = self.p(&self.policy_dir(&c.policy));
            let cfg = self.ini.get_i64(&self.mode, &format!("{}CoreMaxFreq", c.name), 0);
            let actual = fs::read_to_string(format!("{}/scaling_max_freq", dir)).ok().and_then(|x| x.trim().parse::<i64>().ok()).unwrap_or(0);
            let gov = fs::read_to_string(format!("{}/scaling_governor", dir)).map(|x| x.trim().to_string()).unwrap_or_default();
            s.push_str(&format!("\n    {{\"name\": \"{}\", \"policy\": \"{}\", \"config_max\": {}, \"actual_max\": {}, \"governor\": \"{}\"}}", c.name, c.policy, cfg, actual, json_escape(&gov)));
        }
        s.push_str("\n  ]\n}\n");
        let _ = fs::write(format!("{}/daemon.status", self.sd), s);
    }

    fn apply_mode(&mut self, mode: &str) {
        if !MODES.contains(&mode) { return; }
        self.last_error.clear();
        let clusters = self.clusters();
        let governor = self.ini.get_or(mode, "scaling_governor", "");
        let mut applied = 0;
        for c in &clusters {
            let dir_abs = self.policy_dir(&c.policy);
            let min_v = self.ini.get_i64(mode, &format!("{}CoreMinFreq", c.name), 0);
            if min_v > 0 && self.write_node(&format!("{}/scaling_min_freq", dir_abs), &min_v.to_string()) { applied += 1; }
            let max_v = self.ini.get_i64(mode, &format!("{}CoreMaxFreq", c.name), 0);
            let mut max_state = "未配置";
            if max_v > 0 { if self.write_node(&format!("{}/scaling_max_freq", dir_abs), &max_v.to_string()) { applied += 1; max_state = "成功"; } else { max_state = "失败"; } }
            let mut gov_state = "未配置";
            if !governor.is_empty() { if self.write_node(&format!("{}/scaling_governor", dir_abs), &governor) { gov_state = "成功"; } else { gov_state = "失败"; } }
            self.logger.info(&format!("policy{} {}: 上限 {}（{}） 调速器 {}（{}） 最低 {}", c.policy, c.name, max_v, max_state, governor, gov_state, min_v));
        }
        for (cfg_prefix, cg) in [("TopApp", "top-app"), ("ForeGround", "foreground"), ("BackGround", "background")] {
            for (suffix, node) in [("Min", "cpu.uclamp.min"), ("Max", "cpu.uclamp.max")] {
                let key = format!("Uclamp{}{}", cfg_prefix, suffix);
                if let Some(v) = self.ini.get(mode, &key) { let v = v.trim().to_string(); if !v.is_empty() { self.write_node(&format!("/dev/cpuctl/{}/{}", cg, node), &v); } }
            }
        }
        if let Some(v) = self.ini.get(mode, "UclampTopApplatency_sensitive") { let v = v.trim().to_string(); if !v.is_empty() { self.write_node("/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive", &v); } }
        for n in 1..=12 {
            let pname = self.ini.get_or("ParamSchedPath", &format!("ParamSchedPath{}", n), "").trim().to_string();
            if pname.is_empty() { continue; }
            let val = self.ini.get_or(mode, &format!("ParamSched{}", n), "").trim().to_string();
            if val.is_empty() { continue; }
            for c in &clusters {
                let dir = self.p(&self.policy_dir(&c.policy));
                let gov_path = if governor.is_empty() { String::new() } else { format!("{}/{}/{}", dir, governor, pname) };
                if !gov_path.is_empty() && Path::new(&gov_path).exists() {
                    if Self::raw_write(&gov_path, val.as_bytes()).is_ok() { applied += 1; }
                } else {
                    let root_path = format!("{}/{}", dir, pname);
                    if Path::new(&root_path).exists() && Self::raw_write(&root_path, val.as_bytes()).is_ok() { applied += 1; }
                }
            }
        }
        if let Some(v) = self.ini.get(mode, "ufsClkGate") {
            let disable = if v.trim().eq_ignore_ascii_case("true") || v.trim() == "1" { "0" } else { "1" };
            self.write_node("/sys/bus/platform/devices/hi6220-ufs/ufs_clk_gate_disable", disable);
        }
        if let Some(v) = self.ini.get(mode, "NetWorkOpt") {
            let val = if v.trim().eq_ignore_ascii_case("true") || v.trim() == "1" { "50" } else { "0" };
            self.write_node("/proc/sys/net/busy_read", val);
        }
        if self.ini.get_bool("function", "EasScheduler", true) { self.apply_eas(mode); }
        self.last_apply = now_secs();
        self.logger.info(&format!("模式切换 → {}（策略 {} 个簇，写入 {} 项）", mode, clusters.len(), applied));
        self.write_status();
    }

    fn apply_globals(&mut self) {
        self.apply_cpuset();
        self.apply_load_balance();
        self.apply_io();
        self.apply_cpuidle();
        self.apply_affinity();
    }
    fn apply_cpuset(&mut self) {
        if !self.ini.get_bool("function", "cpuset", true) { return; }
        for (key, dir) in [("top_app", "top-app"), ("foreground", "foreground"), ("background", "background"), ("system_background", "system-background"), ("restricted", "restricted")] {
            if let Some(v) = self.ini.get("Cpuset", key) {
                let v = v.trim().to_string();
                if !v.is_empty() { self.write_node_ex(&format!("/dev/cpuset/{}/cpus", dir), &v, true); }
            }
        }
        self.logger.debug("CpuSet 调整完毕");
    }
    fn apply_load_balance(&mut self) {
        if !self.ini.get_bool("function", "LoadBalancing", true) { return; }
        let base = self.p("/dev/cpuset");
        if !Path::new(&base).exists() { return; }
        self.write_node("/dev/cpuset/sched_load_balance", "1");
        self.write_node("/dev/cpuset/sched_relax_domain_level", "0");
        self.write_node("/dev/cpuset/memory_migrate", "0");
        if let Ok(entries) = fs::read_dir(&base) {
            for e in entries.flatten() {
                if !e.path().is_dir() { continue; }
                let prefix = format!("/dev/cpuset/{}", e.file_name().to_string_lossy());
                self.write_node(&format!("{}/sched_load_balance", prefix), "1");
                self.write_node(&format!("{}/sched_relax_domain_level", prefix), "0");
                self.write_node(&format!("{}/memory_migrate", prefix), "0");
            }
        }
    }
    fn apply_eas(&mut self, mode: &str) {
        let g = |d: &Daemon, key: &str, def: &str| d.ini.mode_or_global(mode, "EasSchedulerValue", key, def);
        let schedstats = g(self, "sched_schedstats", "0");
        let min_gran = g(self, "sched_min_granularity_ns", "2000000");
        let wakeup = g(self, "sched_wakeup_granularity_ns", "1500000");
        let nr_migrate = g(self, "sched_nr_migrate", "32");
        self.write_node("/proc/sys/kernel/sched_schedstats", &schedstats);
        self.write_node("/proc/sys/kernel/sched_min_granularity_ns", &min_gran);
        self.write_node("/proc/sys/kernel/sched_nr_migrate", &nr_migrate);
        if !self.write_node("/proc/sys/kernel/sched_wakeup_granularity_ns", &wakeup) { self.write_node("/sys/kernel/debug/sched/wakeup_granularity_ns", &wakeup); }
        let latency = g(self, "sched_latency_ns", "");
        if !latency.is_empty() { self.write_node("/proc/sys/kernel/sched_latency_ns", &latency); }
        let mig = g(self, "sched_migration_cost_ns", "500000");
        if !self.write_node("/proc/sys/kernel/sched_migration_cost_ns", &mig) { self.write_node("/sys/kernel/debug/sched/migration_cost_ns", &mig); }
        let cmin = g(self, "sched_util_clamp_min", "");
        if !cmin.is_empty() { self.write_node("/proc/sys/kernel/sched_util_clamp_min", &cmin); }
        let cmax = g(self, "sched_util_clamp_max", "");
        if !cmax.is_empty() { self.write_node("/proc/sys/kernel/sched_util_clamp_max", &cmax); }
        let base_slice = g(self, "sched_base_slice", "");
        if !base_slice.is_empty() {
            if !self.write_node("/proc/sys/kernel/sched_base_slice", &base_slice) { self.write_node("/sys/kernel/debug/sched/base_slice_ns", &base_slice); }
        }
        if Path::new(&self.p("/proc/sys/kernel/sched_energy_aware")).exists() { self.write_node("/proc/sys/kernel/sched_energy_aware", "1"); }
        self.logger.debug(&format!("CFS/EEVDF 参数已应用（mode={} latency={} mig={} util={}/{} base_slice={}）", mode, latency, mig, cmin, cmax, base_slice));
    }
    fn apply_io(&mut self) {
        if !self.ini.get_bool("function", "AdjIOScheduler", true) { return; }
        let io_opt = self.ini.get_bool("IO_Settings", "IO_optimization", true);
        let want = self.ini.get_or("IO_Settings", "Scheduler", "none").trim().to_string();
        let blocks = self.p("/sys/block");
        let Ok(entries) = fs::read_dir(&blocks) else { return; };
        for e in entries.flatten() {
            let q = e.path().join("queue");
            if !q.is_dir() { continue; }
            let q_str = q.to_string_lossy().to_string();
            if io_opt { let _ = Self::raw_write(&format!("{}/iostats", q_str), b"0"); let _ = Self::raw_write(&format!("{}/nomerges", q_str), b"2"); }
            if !want.is_empty() {
                let sched_path = format!("{}/scheduler", q_str);
                if let Ok(avail) = fs::read_to_string(&sched_path) {
                    let ok = avail.split_whitespace().any(|t| t.trim_matches(|c| c == '[' || c == ']') == want);
                    if ok { let _ = Self::raw_write(&sched_path, want.as_bytes()); }
                }
            }
        }
        self.logger.debug("I/O 调度器与队列优化已应用");
    }
    fn apply_cpuidle(&mut self) {
        if !self.ini.get_bool("function", "CpuIdleScaling_Governor", true) { return; }
        let gov = self.ini.get_or("CpuIdle", "current_governor", "").trim().to_string();
        if gov.is_empty() { return; }
        if let Some(avail) = self.read_node("/sys/devices/system/cpu/cpuidle/available_governors") {
            if !avail.split_whitespace().any(|g| g == gov) { return; }
        }
        self.write_node("/sys/devices/system/cpu/cpuidle/current_governor", &gov);
    }
    fn little_cpu_mask(&self) -> libc::cpu_set_t {
        let mut set: libc::cpu_set_t = unsafe { std::mem::zeroed() };
        let mut cpus: Vec<usize> = Vec::new();
        for c in self.clusters() {
            let p = self.p(&format!("{}/related_cpus", self.policy_dir(&c.policy)));
            if let Ok(s) = fs::read_to_string(&p) {
                for tok in s.trim().split(',') {
                    if let Some((a, b)) = tok.split_once('-') {
                        if let (Ok(a), Ok(b)) = (a.parse::<usize>(), b.parse::<usize>()) { for n in a..=b { cpus.push(n); } }
                    } else if let Ok(n) = tok.parse::<usize>() { cpus.push(n); }
                }
                if !cpus.is_empty() { break; }
            }
        }
        if cpus.is_empty() { cpus.extend(0..=2); }
        for n in cpus { if n < libc::CPU_SETSIZE as usize { unsafe { libc::CPU_SET(n, &mut set); } } }
        set
    }
    fn load_affinity_names(&mut self) {
        let path = format!("{}/affinity.conf", self.sd);
        if !Path::new(&path).exists() { let _ = fs::write(&path, DEFAULT_AFFINITY); }
        let text = fs::read_to_string(&path).unwrap_or_default();
        let mut names: Vec<String> = Vec::new();
        for line in text.lines() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') { continue; }
            for part in line.split(',') { let p = part.trim(); if !p.is_empty() { names.push(p.to_string()); } }
        }
        if names.is_empty() { names = DEFAULT_AFFINITY.lines().filter(|l| !l.starts_with('#') && !l.trim().is_empty()).map(|l| l.trim().to_string()).collect(); }
        self.affinity_names = names;
    }
    fn apply_affinity(&mut self) {
        if !self.ini.get_bool("function", "AffintySetter", true) { return; }
        self.load_affinity_names();
        let set = self.little_cpu_mask();
        let my_pid = std::process::id();
        let mut bound = 0;
        let Ok(procs) = fs::read_dir(self.p("/proc")) else { return; };
        for pe in procs.flatten() {
            let pid_str = pe.file_name().to_string_lossy().to_string();
            if !pid_str.chars().all(|c| c.is_ascii_digit()) { continue; }
            let Ok(pid) = pid_str.parse::<i32>() else { continue; };
            if pid == my_pid as i32 { continue; }
            let Ok(tasks) = fs::read_dir(self.p(&format!("/proc/{}/task", pid_str))) else { continue; };
            for te in tasks.flatten() {
                let tid_str = te.file_name().to_string_lossy().to_string();
                let Ok(comm) = fs::read_to_string(self.p(&format!("/proc/{}/task/{}/comm", pid_str, tid_str))) else { continue; };
                let comm = comm.trim();
                let matched = self.affinity_names.iter().any(|n| {
                    if let Some(prefix) = n.strip_suffix('*') { comm.starts_with(prefix) } else { comm == n || comm.starts_with(n) }
                });
                if !matched { continue; }
                let Ok(tid) = tid_str.parse::<i32>() else { continue; };
                let rc = unsafe { libc::sched_setaffinity(tid, std::mem::size_of::<libc::cpu_set_t>(), &set) };
                if rc == 0 { bound += 1; }
            }
        }
        if bound > 0 { self.logger.debug(&format!("AffintySetter 绑定 {} 个线程到小核簇（白名单 {} 项）", bound, self.affinity_names.len())); }
    }

    fn boost_enabled_for_mode(&self) -> bool {
        if !self.ini.get_bool("function", "LaunchBoost", false) { return false; }
        let modes = self.ini.get_or("LaunchBoost", "Modes", "powersave,balance,performance,fast");
        modes.split(',').map(|s| s.trim()).any(|m| m == self.mode)
    }
    fn trigger_enabled(&self, name: &str) -> bool {
        let t = self.ini.get_or("LaunchBoost", "Trigger", "top-app");
        t.split(',').map(|s| s.trim()).any(|x| x == name)
    }
    fn app_allowed(&self) -> bool {
        let wl = self.ini.get_or("LaunchBoost", "Whitelist", "");
        let bl = self.ini.get_or("LaunchBoost", "Blacklist", "");
        if wl.trim().is_empty() && bl.trim().is_empty() { return true; }
        let tasks = fs::read_to_string(self.p("/dev/cpuset/top-app/tasks")).unwrap_or_default();
        let pid = tasks.lines().next().unwrap_or("").trim().to_string();
        if pid.is_empty() { return wl.trim().is_empty(); }
        let cmd = fs::read_to_string(self.p(&format!("/proc/{}/cmdline", pid))).unwrap_or_default();
        let app = cmd.split('\0').next().unwrap_or("").trim().to_string();
        if app.is_empty() { return wl.trim().is_empty(); }
        let match_list = |list: &str| list.split(',').map(|s| s.trim()).any(|x| !x.is_empty() && (x == app || app.starts_with(x)));
        if !bl.trim().is_empty() && match_list(&bl) { return false; }
        if !wl.trim().is_empty() { return match_list(&wl); }
        true
    }
    fn start_boost(&mut self) {
        if self.boost.is_some() || !self.boost_enabled_for_mode() || !self.app_allowed() { return; }
        let rate = self.ini.get_i64("LaunchBoost", "BoostRateMs", 1000).clamp(100, 10_000) as u64;
        let multi = self.ini.get_f64("LaunchBoost", "FreqMulti", 1.25).clamp(1.0, 3.0);
        let min_freq = self.ini.get_i64("LaunchBoost", "BoostMinFreq", 0).max(0);
        let uclamp_boost = self.ini.get_or("LaunchBoost", "UclampTopAppBoostMin", "25");
        let caps = self.mode_caps(&self.mode);
        if caps.is_empty() { return; }
        for (policy, max) in &caps {
            let hw = self.hardware_max(policy);
            let mut target = (((*max as f64) * multi).round() as i64).max(min_freq);
            if hw > 0 && target > hw { target = hw; }
            let dir = self.p(&self.policy_dir(policy));
            let _ = Self::raw_write(&format!("{}/scaling_max_freq", dir), target.to_string().as_bytes());
        }
        if !uclamp_boost.trim().is_empty() { self.write_node("/dev/cpuctl/top-app/cpu.uclamp.min", uclamp_boost.trim()); }
        let umax = { let v = self.ini.get_or("LaunchBoost", "UclampTopAppBoostMax", ""); if v.trim().is_empty() { self.ini.get_or("CoreAllocation", "cpuctlUclampBoostMax", "") } else { v } };
        if !umax.trim().is_empty() { self.write_node("/dev/cpuctl/top-app/cpu.uclamp.max", umax.trim()); }
        self.boost = Some(BoostState { deadline: Instant::now() + Duration::from_millis(rate), mode: self.mode.clone(), caps });
        self.logger.debug(&format!("触发 LaunchBoost（mode={} multi={} min_freq={} rate={}ms）", self.mode, multi, min_freq, rate));
        self.write_status();
    }
    fn restore_boost(&mut self) {
        let Some(b) = self.boost.take() else { return; };
        if b.mode != self.mode { self.write_status(); return; }
        for (policy, max) in &b.caps {
            let dir = self.p(&self.policy_dir(policy));
            let _ = Self::raw_write(&format!("{}/scaling_max_freq", dir), max.to_string().as_bytes());
        }
        let umin = self.ini.get(self.mode.as_str(), "UclampTopAppMin").map(|s| s.trim().to_string());
        let umax = self.ini.get(self.mode.as_str(), "UclampTopAppMax").map(|s| s.trim().to_string());
        if let Some(v) = umin { if !v.is_empty() { self.write_node("/dev/cpuctl/top-app/cpu.uclamp.min", &v); } }
        if let Some(v) = umax { if !v.is_empty() { self.write_node("/dev/cpuctl/top-app/cpu.uclamp.max", &v); } }
        self.logger.debug("LaunchBoost 结束，已恢复档位上限");
        self.write_status();
    }
    fn poll_touch(&mut self) -> bool {
        let mut fired = false;
        for fd in &self.input_fds {
            let mut buf = [0u8; 512];
            loop {
                let n = unsafe { libc::read(fd.as_raw_fd(), buf.as_mut_ptr() as *mut _, buf.len()) };
                if n <= 0 { break; }
                let mut off = 0;
                while off + 24 <= n as usize {
                    let etype = u16::from_ne_bytes([buf[off + 16], buf[off + 17]]);
                    if etype == 1 || etype == 3 { fired = true; }
                    off += 24;
                }
            }
        }
        fired
    }
    fn poll_unlock(&mut self) -> bool {
        let Some(path) = &self.backlight else { return false; };
        let Ok(s) = fs::read_to_string(self.p(path)) else { return false; };
        let cur = s.trim().parse::<i64>().unwrap_or(self.backlight_last);
        let fired = self.backlight_last == 0 && cur > 0;
        self.backlight_last = cur;
        fired
    }
    fn poll_boost(&mut self) {
        if !self.boost_enabled_for_mode() { if self.boost.is_some() { self.restore_boost(); } return; }
        let mut trigger = false;
        let now = Instant::now();
        let cooldown = self.ini.get_i64("LaunchBoost", "CooldownMs", 500).clamp(0, 60_000) as u64;
        let cooldown_ok = self.last_boost.map(|t| now.duration_since(t) >= Duration::from_millis(cooldown)).unwrap_or(true);
        if self.trigger_enabled("top-app") {
            let content = fs::read_to_string(self.p("/dev/cpuset/top-app/tasks")).or_else(|_| fs::read_to_string(self.p("/dev/cpuset/top-app/cgroup.procs"))).unwrap_or_default();
            if let Some(b) = &self.boost {
                if !content.is_empty() { self.top_app_last = content; }
                if now >= b.deadline { self.restore_boost(); }
            } else if !content.is_empty() && content != self.top_app_last {
                self.top_app_last = content;
                if cooldown_ok { trigger = true; }
            }
        } else if let Some(b) = &self.boost { if now >= b.deadline { self.restore_boost(); } }
        if self.trigger_enabled("touch") && self.poll_touch() && cooldown_ok { trigger = true; }
        if self.trigger_enabled("unlock") && self.poll_unlock() && cooldown_ok { trigger = true; }
        if let Some(fd) = &self.proc_fd {
            let mut buf = [0u8; 1024];
            let n = unsafe { libc::recv(fd.as_raw_fd(), buf.as_mut_ptr() as *mut _, buf.len(), libc::MSG_DONTWAIT) };
            if n > 0 && self.trigger_enabled("top-app") && cooldown_ok { trigger = true; }
        }
        if trigger && self.boost.is_none() { self.last_boost = Some(now); self.start_boost(); }
    }
}

/// 读取当前模式。config.txt 可能正处于写入（被截断）瞬间，读到空/非法内容时短暂重试；
/// 仍非法则返回 None，由调用方保持当前模式，避免误把瞬时状态当成 balance 而重复切档。
fn read_mode_opt(sd: &str) -> Option<String> {
    let path = format!("{}/config.txt", sd);
    for attempt in 0..6 {
        if let Ok(s) = fs::read_to_string(&path) {
            let m = s.trim();
            if MODES.contains(&m) { return Some(m.to_string()); }
        }
        if attempt < 5 { std::thread::sleep(Duration::from_millis(20)); }
    }
    None
}
fn read_mode(sd: &str) -> String { read_mode_opt(sd).unwrap_or_else(|| "balance".to_string()) }
fn read_ini(sd: &str) -> Option<Ini> { fs::read_to_string(format!("{}/config.ini", sd)).ok().map(|t| Ini::parse(&t)) }
fn file_sig(path: &str) -> (u128, u64) {
    match fs::metadata(path) {
        Ok(m) => {
            let mt = m.modified().ok().and_then(|t| t.duration_since(UNIX_EPOCH).ok()).map(|d| d.as_nanos()).unwrap_or(0);
            (mt, m.len())
        }
        Err(_) => (0, 0),
    }
}
struct Watch { fd: Option<OwnedFd>, mtimes: HashMap<String, (u128, u64)> }
impl Watch {
    fn new(sd: &str) -> Self {
        let mut w = Watch { fd: None, mtimes: HashMap::new() };
        w.mtimes.insert("config.txt".into(), file_sig(&format!("{}/config.txt", sd)));
        w.mtimes.insert("config.ini".into(), file_sig(&format!("{}/config.ini", sd)));
        unsafe {
            let fd = libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC);
            if fd >= 0 {
                if let Ok(cpath) = CString::new(sd) {
                    let wd = libc::inotify_add_watch(fd, cpath.as_ptr(), libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO | libc::IN_CREATE | libc::IN_ATTRIB);
                    if wd >= 0 { w.fd = Some(OwnedFd::from_raw_fd(fd)); } else { libc::close(fd); }
                } else { libc::close(fd); }
            }
        }
        w
    }
    fn wait(&self, timeout_ms: i32) {
        if let Some(fd) = &self.fd {
            let mut pfd = libc::pollfd { fd: fd.as_raw_fd(), events: libc::POLLIN, revents: 0 };
            unsafe {
                libc::poll(&mut pfd, 1, timeout_ms);
                let mut buf = [0u8; 4096];
                loop { if libc::read(fd.as_raw_fd(), buf.as_mut_ptr() as *mut _, buf.len()) <= 0 { break; } }
            }
        } else { std::thread::sleep(Duration::from_millis(timeout_ms as u64)); }
    }
    fn poll_changes(&mut self, sd: &str) -> (bool, bool) {
        let mut mode_changed = false;
        let mut ini_changed = false;
        for (name, flag) in [("config.txt", &mut mode_changed), ("config.ini", &mut ini_changed)] {
            let sig = file_sig(&format!("{}/{}", sd, name));
            let old = self.mtimes.get(name).copied().unwrap_or((0, 0));
            if sig != old { self.mtimes.insert(name.to_string(), sig); *flag = true; }
        }
        (mode_changed, ini_changed)
    }
}
fn open_input_fds(sysroot: &str) -> Vec<OwnedFd> {
    let mut out = Vec::new();
    let dir = format!("{}/dev/input", sysroot);
    if let Ok(entries) = fs::read_dir(dir) {
        for e in entries.flatten() {
            let name = e.file_name().to_string_lossy().to_string();
            if !name.starts_with("event") { continue; }
            if let Ok(c) = CString::new(e.path().to_string_lossy().as_bytes()) {
                let fd = unsafe { libc::open(c.as_ptr(), libc::O_RDONLY | libc::O_NONBLOCK | libc::O_CLOEXEC) };
                if fd >= 0 { out.push(unsafe { OwnedFd::from_raw_fd(fd) }); }
            }
        }
    }
    out
}
fn find_backlight(sysroot: &str) -> Option<String> {
    let dir = format!("{}/sys/class/backlight", sysroot);
    if let Ok(entries) = fs::read_dir(dir) {
        for e in entries.flatten() {
            if e.path().join("brightness").exists() { return Some(format!("/sys/class/backlight/{}/brightness", e.file_name().to_string_lossy())); }
        }
    }
    None
}
fn init_proc_connector() -> Option<OwnedFd> {
    unsafe {
        let fd = libc::socket(libc::AF_NETLINK, libc::SOCK_DGRAM | libc::SOCK_CLOEXEC, libc::NETLINK_CONNECTOR);
        if fd < 0 { return None; }
        let mut addr: libc::sockaddr_nl = std::mem::zeroed();
        addr.nl_family = libc::AF_NETLINK as u16;
        addr.nl_pid = std::process::id();
        addr.nl_groups = 1;
        if libc::bind(fd, &addr as *const _ as *const libc::sockaddr, std::mem::size_of::<libc::sockaddr_nl>() as u32) < 0 { libc::close(fd); return None; }
        let mut msg = [0u8; 24];
        msg[0..4].copy_from_slice(&1u32.to_ne_bytes());
        msg[4..8].copy_from_slice(&1u32.to_ne_bytes());
        msg[16..18].copy_from_slice(&4u16.to_ne_bytes());
        msg[20..24].copy_from_slice(&1u32.to_ne_bytes());
        if libc::send(fd, msg.as_ptr() as *const _, msg.len(), 0) < 0 { libc::close(fd); return None; }
        Some(OwnedFd::from_raw_fd(fd))
    }
}
fn print_check(sd: &str, sysroot: &str) {
    let ini = read_ini(sd).unwrap_or_default();
    let mode = read_mode(sd);
    let schema = load_schema();
    println!("sd={} sysroot={} mode={}", sd, sysroot, mode);
    println!("config.ini={} bytes", ini.raw.len());
    let mut d = Daemon {
        sd: sd.to_string(), sysroot: sysroot.to_string(), ini, mode: mode.clone(),
        logger: Logger { path: "/dev/null".to_string(), level: Level::Error, tz_offset: 0 }, schema, warnings: Vec::new(),
        last_apply: 0, last_error: String::new(), boost: None, top_app_last: String::new(), last_boost: None,
        input_fds: Vec::new(), backlight: None, backlight_last: 0, proc_fd: None, affinity_names: Vec::new(),
        soft_skipped: HashSet::new(),
    };
    let warnings = d.validate_config();
    d.warnings = warnings.clone();
    for w in &warnings { println!("WARN: {}", w); }
    let clusters = d.clusters();
    if clusters.is_empty() { println!("未解析到任何 CoreFramework policy（检查 config.ini 的 [CoreFramework]）"); }
    for c in &clusters {
        let dir = d.p(&d.policy_dir(&c.policy));
        let max_v = d.ini.get_i64(&mode, &format!("{}CoreMaxFreq", c.name), 0);
        let gov = d.ini.get_or(&mode, "scaling_governor", "");
        let cur_max = fs::read_to_string(format!("{}/scaling_max_freq", dir)).map(|s| s.trim().to_string()).unwrap_or_else(|e| format!("读取失败({})", e));
        let cur_gov = fs::read_to_string(format!("{}/scaling_governor", dir)).map(|s| s.trim().to_string()).unwrap_or_else(|e| format!("读取失败({})", e));
        let exists = Path::new(&format!("{}/scaling_max_freq", dir)).exists();
        println!("policy{} {}: dir_exists={} config_max={} actual_max={} config_gov={} actual_gov={}", c.policy, c.name, exists, max_v, cur_max, gov, cur_gov);
    }
    for p in ["/dev/cpuctl/top-app/cpu.uclamp.min", "/dev/cpuctl/top-app/cpu.uclamp.max", "/proc/sys/kernel/sched_wakeup_granularity_ns", "/sys/block/sda/queue/scheduler"] {
        println!("{} exists={}", p, Path::new(&d.p(p)).exists());
    }
    if Path::new(&format!("{}/daemon.status", sd)).exists() {
        if let Ok(st) = fs::read_to_string(format!("{}/daemon.status", sd)) { println!("daemon.status:\n{}", st); }
    }
}
fn main() {
    let sd = std::env::var("GCTS_SD").unwrap_or_else(|_| DEFAULT_SD.to_string());
    let sysroot = std::env::var("GCTS_SYSROOT").unwrap_or_default();
    if std::env::args().any(|a| a == "--check") { print_check(&sd, &sysroot); return; }
    let _ = fs::create_dir_all(&sd);
    let ini = match read_ini(&sd) {
        Some(i) => i,
        None => { Logger { path: format!("{}/log.txt", sd), level: Level::Info, tz_offset: 0 }.warn("未读取到 config.ini，使用空配置启动"); Ini::default() }
    };
    let log_level = Level::parse(&ini.get_or("meta", "loglevel", "INFO"));
    let tz_offset = detect_tz_offset();
    let logger = Logger { path: format!("{}/log.txt", sd), level: log_level, tz_offset };
    let mode = read_mode(&sd);
    logger.info(&format!("G_CTS Rust 守护进程启动（version {}, pid {}, sd={}, sysroot={}）", VERSION, std::process::id(), sd, if sysroot.is_empty() { "/" } else { sysroot.as_str() }));
    let schema = load_schema();
    let input_fds = open_input_fds(&sysroot);
    let backlight = find_backlight(&sysroot);
    let backlight_last = backlight.as_ref().and_then(|p| fs::read_to_string(format!("{}{}", sysroot, p)).ok()).and_then(|s| s.trim().parse::<i64>().ok()).unwrap_or(0);
    let proc_fd = init_proc_connector();
    logger.info(&format!("事件源: inotify=启用, input_devices={}, backlight={}, proc_connector={}", input_fds.len(), backlight.is_some(), proc_fd.is_some()));
    let mut d = Daemon {
        sd: sd.clone(), sysroot, ini, mode: mode.clone(), logger, schema, warnings: Vec::new(), last_apply: 0,
        last_error: String::new(), boost: None, top_app_last: String::new(), last_boost: None,
        input_fds, backlight, backlight_last, proc_fd, affinity_names: Vec::new(),
        soft_skipped: HashSet::new(),
    };
    d.warnings = d.validate_config();
    for w in d.warnings.clone() { d.logger.warn(&format!("配置校验: {}", w)); }
    d.logger.info(&format!("名称: {} 版本: {} 模式: {} 校验警告: {}", d.ini.get_or("meta", "name", "未知"), d.ini.get_or("meta", "configVersion", "?"), mode, d.warnings.len()));
    d.top_app_last = fs::read_to_string(d.p("/dev/cpuset/top-app/tasks")).or_else(|_| fs::read_to_string(d.p("/dev/cpuset/top-app/cgroup.procs"))).unwrap_or_default();
    let cluster_desc = d.clusters().iter().map(|c| format!("{}:policy{}", c.name, c.policy)).collect::<Vec<_>>().join(", ");
    d.logger.info(&format!("识别到簇: {}", if cluster_desc.is_empty() { "无（检查 [CoreFramework]）" } else { cluster_desc.as_str() }));
    d.apply_globals();
    d.apply_mode(&mode);
    let mut watch = Watch::new(&sd);
    let mut last_poll = Instant::now();
    loop {
        watch.wait(100);
        let (mode_changed, ini_changed) = watch.poll_changes(&sd);
        let mut reload_mode = false;
        if ini_changed {
            if let Some(new_ini) = read_ini(&sd) {
                if new_ini.raw != d.ini.raw {
                    d.ini = new_ini;
                    d.logger.level = Level::parse(&d.ini.get_or("meta", "loglevel", "INFO"));
                    d.warnings = d.validate_config();
                    for w in d.warnings.clone() { d.logger.warn(&format!("配置校验: {}", w)); }
                    d.logger.info("配置已重新加载（config.ini）");
                    d.boost = None;
                    d.apply_globals();
                    reload_mode = true;
                }
            }
        }
        if mode_changed || reload_mode {
            if let Some(new_mode) = read_mode_opt(&sd) {
                if new_mode != d.mode || reload_mode {
                    if new_mode != d.mode { d.boost = None; d.mode = new_mode.clone(); }
                    d.apply_mode(&new_mode);
                }
            }
        }
        if last_poll.elapsed() >= Duration::from_secs(1) {
            last_poll = Instant::now();
            let (m, i) = watch.poll_changes(&sd);
            if i {
                if let Some(new_ini) = read_ini(&sd) {
                    if new_ini.raw != d.ini.raw {
                        d.ini = new_ini;
                        d.logger.info("配置已重新加载（轮询）");
                        d.warnings = d.validate_config();
                        d.boost = None;
                        d.apply_globals();
                        d.apply_mode(&d.mode.clone());
                    }
                }
            }
            if m {
                if let Some(new_mode) = read_mode_opt(&sd) {
                    if new_mode != d.mode { d.boost = None; d.mode = new_mode.clone(); d.apply_mode(&new_mode); }
                }
            }
        }
        d.poll_boost();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ini_parse_basic() {
        let ini = Ini::parse("[meta]\nname = \"SDM8G2\"\r\n# c\n[powersave]\nUclampTopAppMax = \"80\"\n");
        assert_eq!(ini.get("meta", "name"), Some("SDM8G2"));
        assert_eq!(ini.get("powersave", "UclampTopAppMax"), Some("80"));
        assert!(ini.get("powersave", "missing").is_none());
    }
    #[test]
    fn ini_mode_override() {
        let ini = Ini::parse("[EasSchedulerValue]\nsched_latency_ns = 6000000\n[fast]\nsched_latency_ns = 4000000\n");
        assert_eq!(ini.mode_or_global("fast", "EasSchedulerValue", "sched_latency_ns", ""), "4000000");
        assert_eq!(ini.mode_or_global("balance", "EasSchedulerValue", "sched_latency_ns", ""), "6000000");
    }
    #[test]
    fn schema_loads() {
        let sc = load_schema();
        assert!(sc.keys.contains(&("function".into(), "LaunchBoost".into())));
        assert!(sc.keys.contains(&("LaunchBoost".into(), "Trigger".into())));
        assert!(sc.keys.contains(&("EasSchedulerValue".into(), "sched_base_slice".into())));
        let (_, mn, mx) = sc.ranges.get(&("powersave".into(), "UclampTopAppMax".into())).unwrap();
        assert_eq!((*mn, *mx), (0.0, 100.0));
    }
    #[test]
    fn json_escape_works() {
        assert_eq!(json_escape("a\"b\\c"), "a\\\"b\\\\c");
    }
    #[test]
    fn read_mode_rejects_invalid_and_accepts_valid() {
        let dir = std::env::temp_dir().join(format!("gcts_mode_test_{}", std::process::id()));
        let _ = fs::create_dir_all(&dir);
        let sd = dir.to_string_lossy().to_string();
        fs::write(format!("{}/config.txt", sd), "").unwrap();
        assert_eq!(read_mode_opt(&sd), None);
        fs::write(format!("{}/config.txt", sd), "bogus\n").unwrap();
        assert_eq!(read_mode_opt(&sd), None);
        fs::write(format!("{}/config.txt", sd), "powersave\n").unwrap();
        assert_eq!(read_mode_opt(&sd).as_deref(), Some("powersave"));
        let _ = fs::remove_dir_all(&dir);
    }
}
