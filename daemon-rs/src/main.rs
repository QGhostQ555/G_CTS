//! G_CTS Rust 调度守护进程（Phase 1 + Phase 2）
//!
//! 兼容原 `MW_CpuSpeedController` 的 config.ini / config.txt 配置与 sysfs 行为：
//! - 读取 `$SD/config.ini`（INI）与 `$SD/config.txt`（当前模式）
//! - inotify 监听 `$SD`（+ 1s mtime 轮询兜底），配置/模式变化时重新应用
//! - 四档：cpufreq min/max/governor、uclamp、ParamSched1..12、cpuset、ufsClkGate、NetWorkOpt
//! - 全局：EasScheduler、LoadBalancing、AdjIOScheduler、CpuIdleScaling_Governor、AffintySetter
//! - LaunchBoost：单线程定时器状态机（不再与模式切换竞争）
//!
//! 相对预编译版的改进（参考 CHIRI）：
//! - LaunchBoost 升频/恢复在同一事件循环内完成，模式切换时取消旧 Boost，不会把旧档位上限写回
//! - AdjIOScheduler 对所有支持目标 scheduler 的块设备队列写入（不再硬编码 sda）
//! - EasScheduler 写 `sched_migration_cost_ns=500000`（内核默认 0.5ms，原二进制硬编码疑似 5ms）
//!   并在新内核上回退 `/sys/kernel/debug/sched/{wakeup_granularity_ns,migration_cost_ns}`
//! - AffintySetter 绑定到实际小核簇（CoreFramework 首个 policy 的 related_cpus），8G3 不再误绑大核
//! - CPUIdle governor 仅在 `available_governors` 支持时写入

use std::collections::HashMap;
use std::ffi::CString;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::thread;
use std::time::{Duration, Instant, UNIX_EPOCH};

const DEFAULT_SD: &str = "/sdcard/Android/MW_CpuSpeedController";
const MODES: [&str; 4] = ["powersave", "balance", "performance", "fast"];
const CLUSTERS: [(&str, &str); 4] = [
    ("Small", "SmallCorePath"),
    ("Medium", "MediumCorePath"),
    ("Big", "BigCorePath"),
    ("SuperBig", "SuperBigCorePath"),
];

/* ───────── INI 解析 ───────── */

#[derive(Clone, Debug, Default)]
struct Ini {
    map: HashMap<(String, String), String>,
    raw: String,
}

impl Ini {
    fn parse(text: &str) -> Self {
        let mut map = HashMap::new();
        let mut sec = String::new();
        for line in text.lines() {
            let line = line.trim_start_matches('\u{feff}').trim();
            if line.is_empty() || line.starts_with('#') || line.starts_with(';') {
                continue;
            }
            if let Some(rest) = line.strip_prefix('[') {
                if let Some(end) = rest.find(']') {
                    sec = rest[..end].trim().to_string();
                }
                continue;
            }
            if let Some(eq) = line.find('=') {
                let key = line[..eq].trim();
                if key.is_empty() || sec.is_empty() {
                    continue;
                }
                let mut val = line[eq + 1..].trim().to_string();
                if val.len() >= 2
                    && ((val.starts_with('"') && val.ends_with('"'))
                        || (val.starts_with('\'') && val.ends_with('\'')))
                {
                    val = val[1..val.len() - 1].to_string();
                }
                map.insert((sec.clone(), key.to_string()), val);
            }
        }
        Ini {
            map,
            raw: text.to_string(),
        }
    }

    fn get(&self, sec: &str, key: &str) -> Option<&str> {
        self.map
            .get(&(sec.to_string(), key.to_string()))
            .map(|s| s.as_str())
    }

    fn get_or(&self, sec: &str, key: &str, default: &str) -> String {
        self.get(sec, key).unwrap_or(default).to_string()
    }

    fn get_bool(&self, sec: &str, key: &str, default: bool) -> bool {
        match self.get(sec, key) {
            Some(v) => {
                let v = v.trim().to_ascii_lowercase();
                matches!(v.as_str(), "true" | "1" | "on" | "yes")
            }
            None => default,
        }
    }

    fn get_i64(&self, sec: &str, key: &str, default: i64) -> i64 {
        self.get(sec, key)
            .and_then(|v| v.trim().parse::<i64>().ok())
            .unwrap_or(default)
    }
}

/* ───────── 日志 ───────── */

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Level {
    Debug = 0,
    Info = 1,
    Warn = 2,
    Error = 3,
}

impl Level {
    fn parse(s: &str) -> Level {
        match s.trim().to_ascii_uppercase().as_str() {
            "DEBUG" => Level::Debug,
            "WARNING" | "WARN" => Level::Warn,
            "ERROR" => Level::Error,
            _ => Level::Info,
        }
    }
    fn as_str(self) -> &'static str {
        match self {
            Level::Debug => "DEBUG",
            Level::Info => "INFO",
            Level::Warn => "WARNING",
            Level::Error => "ERROR",
        }
    }
}

struct Logger {
    path: String,
    level: Level,
}

fn local_time_string() -> String {
    unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut tm: libc::tm = std::mem::zeroed();
        if libc::localtime_r(&now, &mut tm).is_null() {
            return format!("{}", now);
        }
        format!(
            "{:04}-{:02}-{:02} {:02}:{:02}:{:02}",
            tm.tm_year + 1900,
            tm.tm_mon + 1,
            tm.tm_mday,
            tm.tm_hour,
            tm.tm_min,
            tm.tm_sec
        )
    }
}

impl Logger {
    fn log(&self, lvl: Level, msg: &str) {
        if lvl < self.level {
            return;
        }
        if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(&self.path) {
            let _ = writeln!(f, "[{}] {}: {}", local_time_string(), lvl.as_str(), msg);
        }
    }
    fn debug(&self, m: &str) {
        self.log(Level::Debug, m);
    }
    fn info(&self, m: &str) {
        self.log(Level::Info, m);
    }
    fn warn(&self, m: &str) {
        self.log(Level::Warn, m);
    }
}

/* ───────── 守护进程状态 ───────── */

struct Cluster {
    name: &'static str,
    policy: String,
}

struct BoostState {
    deadline: Instant,
    mode: String,
    caps: Vec<(String, i64)>,
}

struct Daemon {
    sysroot: String,
    ini: Ini,
    mode: String,
    logger: Logger,
    boost: Option<BoostState>,
    top_app_last: String,
    last_boost: Option<Instant>,
}

impl Daemon {
    fn p(&self, abs: &str) -> String {
        format!("{}{}", self.sysroot, abs)
    }

    fn raw_write(path: &str, data: &[u8]) -> std::io::Result<()> {
        let c = CString::new(path)
            .map_err(|_| std::io::Error::new(std::io::ErrorKind::InvalidInput, "path contains NUL"))?;
        // 用 O_WRONLY 打开（不带 O_CREAT/O_TRUNC），与 sysfs/procfs 写入惯例一致
        let fd = unsafe { libc::open(c.as_ptr(), libc::O_WRONLY | libc::O_CLOEXEC) };
        if fd < 0 {
            return Err(std::io::Error::last_os_error());
        }
        let n = unsafe { libc::write(fd, data.as_ptr() as *const libc::c_void, data.len()) };
        let err = if n < 0 {
            Some(std::io::Error::last_os_error())
        } else if (n as usize) < data.len() {
            Some(std::io::Error::new(
                std::io::ErrorKind::WriteZero,
                format!("short write {}/{}", n, data.len()),
            ))
        } else {
            None
        };
        unsafe {
            libc::close(fd);
        }
        match err {
            Some(e) => Err(e),
            None => Ok(()),
        }
    }

    fn write_node(&self, abs: &str, val: &str) -> bool {
        let path = self.p(abs);
        if !Path::new(&path).exists() {
            self.logger.debug(&format!("节点不存在，跳过 {} = {}", abs, val));
            return false;
        }
        match Self::raw_write(&path, val.as_bytes()) {
            Ok(()) => {
                self.logger.debug(&format!("写入 {} = {} 成功", abs, val));
                true
            }
            Err(e) => {
                // 权限回退：部分内核 sysfs 为 0444，chmod 0644 重试后恢复原权限
                let old_mode = fs::metadata(&path)
                    .ok()
                    .map(|m| m.permissions().mode() & 0o7777);
                let can_retry = matches!(
                    e.raw_os_error(),
                    Some(libc::EACCES) | Some(libc::EPERM) | Some(libc::EROFS)
                );
                if can_retry {
                    if let Ok(cpath) = CString::new(path.as_str()) {
                        if unsafe { libc::chmod(cpath.as_ptr(), 0o644) } == 0 {
                            let retry = Self::raw_write(&path, val.as_bytes());
                            if let Some(old) = old_mode {
                                if old != 0o644 {
                                    let _ = unsafe { libc::chmod(cpath.as_ptr(), old as libc::mode_t) };
                                }
                            }
                            if retry.is_ok() {
                                self.logger.debug(&format!(
                                    "写入 {} = {} 成功（chmod 回退）",
                                    abs, val
                                ));
                                return true;
                            }
                        }
                    }
                }
                self.logger.warn(&format!(
                    "写入失败 {} = {}: {}（errno={:?}）",
                    abs,
                    val,
                    e,
                    e.raw_os_error()
                ));
                false
            }
        }
    }

    fn read_node(&self, abs: &str) -> Option<String> {
        fs::read_to_string(self.p(abs)).ok().map(|s| s.trim().to_string())
    }

    fn clusters(&self) -> Vec<Cluster> {
        let mut out = Vec::new();
        for (name, key) in CLUSTERS {
            if let Some(policy) = self.ini.get("CoreFramework", key) {
                let policy = policy.trim();
                if !policy.is_empty() {
                    out.push(Cluster {
                        name,
                        policy: policy.to_string(),
                    });
                }
            }
        }
        out
    }

    fn policy_dir(&self, policy: &str) -> String {
        format!("/sys/devices/system/cpu/cpufreq/policy{}", policy)
    }

    fn hardware_max(&self, policy: &str) -> i64 {
        let dir = self.p(&self.policy_dir(policy));
        if let Ok(s) = fs::read_to_string(format!("{}/scaling_available_frequencies", dir)) {
            if let Some(max) = s.split_whitespace().filter_map(|x| x.parse::<i64>().ok()).max() {
                return max;
            }
        }
        if let Ok(s) = fs::read_to_string(format!("{}/cpuinfo_max_freq", dir)) {
            if let Ok(v) = s.trim().parse::<i64>() {
                return v;
            }
        }
        0
    }

    fn mode_caps(&self, mode: &str) -> Vec<(String, i64)> {
        let mut out = Vec::new();
        for c in self.clusters() {
            let key = format!("{}CoreMaxFreq", c.name);
            let v = self.ini.get_i64(mode, &key, 0);
            if v > 0 {
                out.push((c.policy.clone(), v));
            }
        }
        out
    }

    /* ───────── 模式应用 ───────── */

    fn apply_mode(&mut self, mode: &str) {
        if !MODES.contains(&mode) {
            return;
        }
        let clusters = self.clusters();
        let governor = self.ini.get_or(mode, "scaling_governor", "");
        let mut applied = 0;

        // 1. cpufreq min/max/governor
        for c in &clusters {
            let dir_abs = self.policy_dir(&c.policy);
            let min_key = format!("{}CoreMinFreq", c.name);
            let max_key = format!("{}CoreMaxFreq", c.name);
            let min_v = self.ini.get_i64(mode, &min_key, 0);
            if min_v > 0 {
                if self.write_node(&format!("{}/scaling_min_freq", dir_abs), &min_v.to_string()) {
                    applied += 1;
                }
            }
            let max_v = self.ini.get_i64(mode, &max_key, 0);
            let mut max_state = "未配置";
            if max_v > 0 {
                if self.write_node(&format!("{}/scaling_max_freq", dir_abs), &max_v.to_string()) {
                    applied += 1;
                    max_state = "成功";
                } else {
                    max_state = "失败";
                }
            }
            let mut gov_state = "未配置";
            if !governor.is_empty() {
                if self.write_node(&format!("{}/scaling_governor", dir_abs), &governor) {
                    gov_state = "成功";
                } else {
                    gov_state = "失败";
                }
            }
            self.logger.info(&format!(
                "policy{} {}: 上限 {}（{}） 调速器 {}（{}） 最低 {}",
                c.policy, c.name, max_v, max_state, governor, gov_state, min_v
            ));
        }

        // 2. uclamp（top-app / foreground / background）
        let uclamp_groups = [
            ("TopApp", "top-app"),
            ("ForeGround", "foreground"),
            ("BackGround", "background"),
        ];
        for (cfg_prefix, cg) in uclamp_groups {
            for (suffix, node) in [("Min", "cpu.uclamp.min"), ("Max", "cpu.uclamp.max")] {
                let key = format!("Uclamp{}{}", cfg_prefix, suffix);
                if let Some(v) = self.ini.get(mode, &key) {
                    if !v.trim().is_empty() {
                        self.write_node(
                            &format!("/dev/cpuctl/{}/{}", cg, node),
                            v.trim(),
                        );
                    }
                }
            }
        }
        if let Some(v) = self.ini.get(mode, "UclampTopApplatency_sensitive") {
            let v = v.trim();
            if !v.is_empty() {
                self.write_node(
                    "/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive",
                    v,
                );
            }
        }

        // 3. ParamSched1..12（按调速器子目录写入，回退 policy 根目录）
        for n in 1..=12 {
            let pname = self.ini.get_or("ParamSchedPath", &format!("ParamSchedPath{}", n), "");
            let pname = pname.trim().to_string();
            if pname.is_empty() {
                continue;
            }
            let val = self.ini.get_or(mode, &format!("ParamSched{}", n), "");
            let val = val.trim().to_string();
            if val.is_empty() {
                continue;
            }
            for c in &clusters {
                let dir = self.p(&self.policy_dir(&c.policy));
                let gov_path = if governor.is_empty() {
                    String::new()
                } else {
                    format!("{}/{}/{}", dir, governor, pname)
                };
                if !gov_path.is_empty() && Path::new(&gov_path).exists() {
                    if fs::write(&gov_path, val.as_bytes()).is_ok() {
                        applied += 1;
                    }
                } else {
                    let root_path = format!("{}/{}", dir, pname);
                    if Path::new(&root_path).exists() && fs::write(&root_path, val.as_bytes()).is_ok()
                    {
                        applied += 1;
                    }
                }
            }
        }

        // 4. ufsClkGate（老华为节点，存在才写；开启门控=0，关闭门控=1）
        if let Some(v) = self.ini.get(mode, "ufsClkGate") {
            let disable = if v.trim().eq_ignore_ascii_case("true") || v.trim() == "1" {
                "0"
            } else {
                "1"
            };
            self.write_node(
                "/sys/bus/platform/devices/hi6220-ufs/ufs_clk_gate_disable",
                disable,
            );
        }

        // 5. NetWorkOpt（busy_read 50us 降低网络收发延迟）
        if let Some(v) = self.ini.get(mode, "NetWorkOpt") {
            let val = if v.trim().eq_ignore_ascii_case("true") || v.trim() == "1" {
                "50"
            } else {
                "0"
            };
            self.write_node("/proc/sys/net/busy_read", val);
        }

        self.logger.info(&format!(
            "模式切换 → {}（策略 {} 个簇，写入 {} 项）",
            mode,
            clusters.len(),
            applied
        ));
    }

    /* ───────── 全局功能 ───────── */

    fn apply_globals(&mut self) {
        self.apply_cpuset();
        self.apply_load_balance();
        self.apply_eas();
        self.apply_io();
        self.apply_cpuidle();
        self.apply_affinity();
    }

    fn apply_cpuset(&self) {
        if !self.ini.get_bool("function", "cpuset", true) {
            return;
        }
        let groups = [
            ("top_app", "top-app"),
            ("foreground", "foreground"),
            ("background", "background"),
            ("system_background", "system-background"),
            ("restricted", "restricted"),
        ];
        for (key, dir) in groups {
            if let Some(v) = self.ini.get("Cpuset", key) {
                let v = v.trim();
                if !v.is_empty() {
                    self.write_node(&format!("/dev/cpuset/{}/cpus", dir), v);
                }
            }
        }
        self.logger.debug("CpuSet 调整完毕");
    }

    fn apply_load_balance(&self) {
        if !self.ini.get_bool("function", "LoadBalancing", true) {
            return;
        }
        let base = self.p("/dev/cpuset");
        if !Path::new(&base).exists() {
            return;
        }
        self.write_node("/dev/cpuset/sched_load_balance", "1");
        self.write_node("/dev/cpuset/sched_relax_domain_level", "0");
        self.write_node("/dev/cpuset/memory_migrate", "0");
        if let Ok(entries) = fs::read_dir(&base) {
            for e in entries.flatten() {
                if !e.path().is_dir() {
                    continue;
                }
                let name = e.file_name().to_string_lossy().to_string();
                let prefix = format!("/dev/cpuset/{}", name);
                self.write_node(&format!("{}/sched_load_balance", prefix), "1");
                self.write_node(&format!("{}/sched_relax_domain_level", prefix), "0");
                self.write_node(&format!("{}/memory_migrate", prefix), "0");
            }
        }
    }

    fn apply_eas(&self) {
        if !self.ini.get_bool("function", "EasScheduler", true) {
            return;
        }
        let schedstats = self
            .ini
            .get_or("EasSchedulerValue", "sched_schedstats", "0");
        let min_gran = self
            .ini
            .get_or("EasSchedulerValue", "sched_min_granularity_ns", "2000000");
        let wakeup = self
            .ini
            .get_or("EasSchedulerValue", "sched_wakeup_granularity_ns", "1500000");
        let nr_migrate = self
            .ini
            .get_or("EasSchedulerValue", "sched_nr_migrate", "32");
        self.write_node("/proc/sys/kernel/sched_schedstats", &schedstats);
        self.write_node("/proc/sys/kernel/sched_min_granularity_ns", &min_gran);
        self.write_node("/proc/sys/kernel/sched_nr_migrate", &nr_migrate);
        if !self.write_node("/proc/sys/kernel/sched_wakeup_granularity_ns", &wakeup) {
            self.write_node(
                "/sys/kernel/debug/sched/wakeup_granularity_ns",
                &wakeup,
            );
        }
        // 改进：内核默认 0.5ms，避免原二进制疑似 5ms 导致的迁移迟缓
        if !self.write_node("/proc/sys/kernel/sched_migration_cost_ns", "500000") {
            self.write_node("/sys/kernel/debug/sched/migration_cost_ns", "500000");
        }
        if Path::new(&self.p("/proc/sys/kernel/sched_energy_aware")).exists() {
            self.write_node("/proc/sys/kernel/sched_energy_aware", "1");
        }
        self.logger.debug("EAS/CFS 参数已应用");
    }

    fn apply_io(&self) {
        if !self.ini.get_bool("function", "AdjIOScheduler", true) {
            return;
        }
        let io_opt = self.ini.get_bool("IO_Settings", "IO_optimization", true);
        let want = self
            .ini
            .get_or("IO_Settings", "Scheduler", "none")
            .trim()
            .to_string();
        let blocks = self.p("/sys/block");
        let Ok(entries) = fs::read_dir(&blocks) else {
            return;
        };
        for e in entries.flatten() {
            let q = e.path().join("queue");
            if !q.is_dir() {
                continue;
            }
            let q_str = q.to_string_lossy().to_string();
            if io_opt {
                let _ = fs::write(format!("{}/iostats", q_str), b"0");
                let _ = fs::write(format!("{}/nomerges", q_str), b"2");
            }
            if !want.is_empty() {
                let sched_path = format!("{}/scheduler", q_str);
                if let Ok(avail) = fs::read_to_string(&sched_path) {
                    let ok = avail
                        .split_whitespace()
                        .any(|t| t.trim_matches(|c| c == '[' || c == ']') == want);
                    if ok {
                        let _ = fs::write(&sched_path, want.as_bytes());
                    }
                }
            }
        }
        self.logger.debug("I/O 调度器与队列优化已应用");
    }

    fn apply_cpuidle(&self) {
        if !self.ini.get_bool("function", "CpuIdleScaling_Governor", true) {
            return;
        }
        let gov = self
            .ini
            .get_or("CpuIdle", "current_governor", "")
            .trim()
            .to_string();
        if gov.is_empty() {
            return;
        }
        if let Some(avail) = self.read_node("/sys/devices/system/cpu/cpuidle/available_governors") {
            if !avail.split_whitespace().any(|g| g == gov) {
                return;
            }
        }
        self.write_node("/sys/devices/system/cpu/cpuidle/current_governor", &gov);
    }

    fn little_cpu_mask(&self) -> libc::cpu_set_t {
        let mut set: libc::cpu_set_t = unsafe { std::mem::zeroed() };
        let mut cpus: Vec<usize> = Vec::new();
        // 优先使用首个已配置 policy 的 related_cpus（小核簇），回退 0-2
        for c in self.clusters() {
            let p = self.p(&format!(
                "{}/related_cpus",
                self.policy_dir(&c.policy)
            ));
            if let Ok(s) = fs::read_to_string(&p) {
                for tok in s.trim().split(',') {
                    if let Some((a, b)) = tok.split_once('-') {
                        if let (Ok(a), Ok(b)) = (a.parse::<usize>(), b.parse::<usize>()) {
                            for n in a..=b {
                                cpus.push(n);
                            }
                        }
                    } else if let Ok(n) = tok.parse::<usize>() {
                        cpus.push(n);
                    }
                }
                if !cpus.is_empty() {
                    break;
                }
            }
        }
        if cpus.is_empty() {
            cpus.extend(0..=2);
        }
        for n in cpus {
            if n < libc::CPU_SETSIZE as usize {
                unsafe {
                    libc::CPU_SET(n, &mut set);
                }
            }
        }
        set
    }

    fn apply_affinity(&self) {
        if !self.ini.get_bool("function", "AffintySetter", true) {
            return;
        }
        let set = self.little_cpu_mask();
        let my_pid = std::process::id();
        let names = [
            "kswapd",
            "kcompactd",
            "logd",
            "magiskd",
            "zygiskd",
            "init",
            "sensors",
            "android.hardware.sensors",
        ];
        let mut bound = 0;
        let Ok(procs) = fs::read_dir(self.p("/proc")) else {
            return;
        };
        for pe in procs.flatten() {
            let pid_str = pe.file_name().to_string_lossy().to_string();
            if !pid_str.chars().all(|c| c.is_ascii_digit()) {
                continue;
            }
            let Ok(pid) = pid_str.parse::<i32>() else {
                continue;
            };
            if pid == my_pid as i32 {
                continue;
            }
            let tasks_dir = self.p(&format!("/proc/{}/task", pid_str));
            let Ok(tasks) = fs::read_dir(&tasks_dir) else {
                continue;
            };
            for te in tasks.flatten() {
                let tid_str = te.file_name().to_string_lossy().to_string();
                let comm_path = self.p(&format!("/proc/{}/task/{}/comm", pid_str, tid_str));
                let Ok(comm) = fs::read_to_string(&comm_path) else {
                    continue;
                };
                let comm = comm.trim();
                if !names.iter().any(|n| comm == *n || comm.starts_with(n)) {
                    continue;
                }
                let Ok(tid) = tid_str.parse::<i32>() else {
                    continue;
                };
                let rc = unsafe {
                    libc::sched_setaffinity(tid, std::mem::size_of::<libc::cpu_set_t>(), &set)
                };
                if rc == 0 {
                    bound += 1;
                }
            }
        }
        if bound > 0 {
            self.logger
                .debug(&format!("AffintySetter 绑定 {} 个系统线程到小核簇", bound));
        }
    }

    /* ───────── LaunchBoost（单线程定时器状态机） ───────── */

    fn launch_boost_enabled(&self) -> bool {
        self.ini.get_bool("function", "LaunchBoost", false)
    }

    fn start_boost(&mut self) {
        if self.boost.is_some() {
            return;
        }
        let rate = self.ini.get_i64("LaunchBoost", "BoostRateMs", 1000).clamp(100, 10_000) as u64;
        let multi = self
            .ini
            .get("LaunchBoost", "FreqMulti")
            .and_then(|v| v.trim().parse::<f64>().ok())
            .unwrap_or(1.25)
            .clamp(1.0, 3.0);
        let uclamp_boost = self
            .ini
            .get_or("LaunchBoost", "UclampTopAppBoostMin", "25");
        let caps = self.mode_caps(&self.mode);
        if caps.is_empty() {
            return;
        }
        for (policy, max) in &caps {
            let hw = self.hardware_max(policy);
            let mut target = ((*max as f64) * multi).round() as i64;
            if hw > 0 && target > hw {
                target = hw;
            }
            let dir = self.p(&self.policy_dir(policy));
            let _ = fs::write(format!("{}/scaling_max_freq", dir), target.to_string());
        }
        if !uclamp_boost.trim().is_empty() {
            self.write_node("/dev/cpuctl/top-app/cpu.uclamp.min", uclamp_boost.trim());
        }
        // CoreAllocation: 可选 boost 期 uclamp.max 上限
        if let Some(v) = self.ini.get("CoreAllocation", "cpuctlUclampBoostMax") {
            if !v.trim().is_empty() {
                self.write_node("/dev/cpuctl/top-app/cpu.uclamp.max", v.trim());
            }
        }
        self.boost = Some(BoostState {
            deadline: Instant::now() + Duration::from_millis(rate),
            mode: self.mode.clone(),
            caps,
        });
        self.logger.debug("前台进程已切换，触发 LaunchBoost");
    }

    fn restore_boost(&mut self) {
        let Some(b) = self.boost.take() else {
            return;
        };
        // 仅当模式未变化时恢复；模式已变化则新档位已由 apply_mode 写入
        if b.mode != self.mode {
            return;
        }
        for (policy, max) in &b.caps {
            let dir = self.p(&self.policy_dir(policy));
            let _ = fs::write(format!("{}/scaling_max_freq", dir), max.to_string());
        }
        if let Some(v) = self.ini.get(self.mode.as_str(), "UclampTopAppMin") {
            self.write_node("/dev/cpuctl/top-app/cpu.uclamp.min", v.trim());
        }
        if let Some(v) = self.ini.get(self.mode.as_str(), "UclampTopAppMax") {
            self.write_node("/dev/cpuctl/top-app/cpu.uclamp.max", v.trim());
        }
        self.logger.debug("LaunchBoost 结束，已恢复档位上限");
    }

    fn poll_boost(&mut self) {
        if !self.launch_boost_enabled() {
            if self.boost.is_some() {
                self.restore_boost();
            }
            return;
        }
        // 监视 top-app 任务列表变化作为前台切换事件
        let content = fs::read_to_string(self.p("/dev/cpuset/top-app/tasks"))
            .or_else(|_| fs::read_to_string(self.p("/dev/cpuset/top-app/cgroup.procs")))
            .unwrap_or_default();
        if let Some(b) = &self.boost {
            if !content.is_empty() {
                self.top_app_last = content;
            }
            if Instant::now() >= b.deadline {
                self.restore_boost();
            }
            return;
        }
        if content.is_empty() || content == self.top_app_last {
            return;
        }
        self.top_app_last = content;
        let now = Instant::now();
        if let Some(last) = self.last_boost {
            if now.duration_since(last) < Duration::from_millis(500) {
                return;
            }
        }
        self.last_boost = Some(now);
        self.start_boost();
    }
}

/* ───────── 事件循环 ───────── */

fn read_mode(sd: &str) -> String {
    fs::read_to_string(format!("{}/config.txt", sd))
        .map(|s| s.trim().to_string())
        .ok()
        .filter(|m| MODES.contains(&m.as_str()))
        .unwrap_or_else(|| "balance".to_string())
}

fn read_ini(sd: &str) -> Option<Ini> {
    fs::read_to_string(format!("{}/config.ini", sd))
        .ok()
        .map(|t| Ini::parse(&t))
}

struct Watch {
    fd: Option<OwnedFd>,
    mtimes: HashMap<String, (u128, u64)>,
}

impl Watch {
    fn new(sd: &str) -> Self {
        let mut w = Watch {
            fd: None,
            mtimes: HashMap::new(),
        };
        w.mtimes.insert("config.txt".into(), file_sig(&format!("{}/config.txt", sd)));
        w.mtimes.insert("config.ini".into(), file_sig(&format!("{}/config.ini", sd)));
        unsafe {
            let fd = libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC);
            if fd >= 0 {
                if let Ok(cpath) = CString::new(sd) {
                    let wd = libc::inotify_add_watch(
                        fd,
                        cpath.as_ptr(),
                        libc::IN_CLOSE_WRITE
                            | libc::IN_MOVED_TO
                            | libc::IN_CREATE
                            | libc::IN_ATTRIB,
                    );
                    if wd >= 0 {
                        w.fd = Some(OwnedFd::from_raw_fd(fd));
                    } else {
                        libc::close(fd);
                    }
                } else {
                    libc::close(fd);
                }
            }
        }
        w
    }

    fn wait(&self, timeout_ms: i32) {
        if let Some(fd) = &self.fd {
            let mut pfd = libc::pollfd {
                fd: fd.as_raw_fd(),
                events: libc::POLLIN,
                revents: 0,
            };
            unsafe {
                libc::poll(&mut pfd, 1, timeout_ms);
                let mut buf = [0u8; 4096];
                loop {
                    let n = libc::read(fd.as_raw_fd(), buf.as_mut_ptr() as *mut _, buf.len());
                    if n <= 0 {
                        break;
                    }
                }
            }
        } else {
            thread::sleep(Duration::from_millis(timeout_ms as u64));
        }
    }

    fn poll_changes(&mut self, sd: &str) -> (bool, bool) {
        let mut mode_changed = false;
        let mut ini_changed = false;
        for (name, flag) in [("config.txt", &mut mode_changed), ("config.ini", &mut ini_changed)] {
            let sig = file_sig(&format!("{}/{}", sd, name));
            let old = self.mtimes.get(name).copied().unwrap_or((0, 0));
            if sig != old {
                self.mtimes.insert(name.to_string(), sig);
                *flag = true;
            }
        }
        (mode_changed, ini_changed)
    }
}

fn file_sig(path: &str) -> (u128, u64) {
    match fs::metadata(path) {
        Ok(m) => {
            let mt = m
                .modified()
                .ok()
                .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_nanos())
                .unwrap_or(0);
            (mt, m.len())
        }
        Err(_) => (0, 0),
    }
}

fn print_check(sd: &str, sysroot: &str) {
    let ini = read_ini(sd).unwrap_or_default();
    let mode = read_mode(sd);
    println!("sd={} sysroot={} mode={}", sd, sysroot, mode);
    println!("config.ini={} bytes", ini.raw.len());
    let d = Daemon {
        sysroot: sysroot.to_string(),
        ini,
        mode: mode.clone(),
        logger: Logger {
            path: "/dev/null".to_string(),
            level: Level::Error,
        },
        boost: None,
        top_app_last: String::new(),
        last_boost: None,
    };
    let clusters = d.clusters();
    if clusters.is_empty() {
        println!("未解析到任何 CoreFramework policy（检查 config.ini 的 [CoreFramework]）");
    }
    for c in &clusters {
        let dir = d.p(&d.policy_dir(&c.policy));
        let max_v = d.ini.get_i64(&mode, &format!("{}CoreMaxFreq", c.name), 0);
        let gov = d.ini.get_or(&mode, "scaling_governor", "");
        let cur_max = fs::read_to_string(format!("{}/scaling_max_freq", dir))
            .map(|s| s.trim().to_string())
            .unwrap_or_else(|e| format!("读取失败({})", e));
        let cur_gov = fs::read_to_string(format!("{}/scaling_governor", dir))
            .map(|s| s.trim().to_string())
            .unwrap_or_else(|e| format!("读取失败({})", e));
        let exists = Path::new(&format!("{}/scaling_max_freq", dir)).exists();
        println!(
            "policy{} {}: dir_exists={} config_max={} actual_max={} config_gov={} actual_gov={}",
            c.policy, c.name, exists, max_v, cur_max, gov, cur_gov
        );
    }
    for p in [
        "/dev/cpuctl/top-app/cpu.uclamp.min",
        "/dev/cpuctl/top-app/cpu.uclamp.max",
        "/proc/sys/kernel/sched_wakeup_granularity_ns",
        "/sys/block/sda/queue/scheduler",
    ] {
        let full = d.p(p);
        println!("{} exists={}", p, Path::new(&full).exists());
    }
}

fn main() {
    let sd = std::env::var("GCTS_SD").unwrap_or_else(|_| DEFAULT_SD.to_string());
    let sysroot = std::env::var("GCTS_SYSROOT").unwrap_or_default();
    if std::env::args().any(|a| a == "--check") {
        print_check(&sd, &sysroot);
        return;
    }
    let _ = fs::create_dir_all(&sd);
    let ini = match read_ini(&sd) {
        Some(i) => i,
        None => {
            Logger {
                path: format!("{}/log.txt", sd),
                level: Level::Info,
            }
            .warn("未读取到 config.ini，使用空配置启动");
            Ini::default()
        }
    };
    let log_level = Level::parse(&ini.get_or("meta", "loglevel", "INFO"));
    let logger = Logger {
        path: format!("{}/log.txt", sd),
        level: log_level,
    };
    let mode = read_mode(&sd);
    logger.info(&format!(
        "G_CTS Rust 守护进程启动（version 0.1.0, pid {}, sd={}, sysroot={}）",
        std::process::id(),
        sd,
        if sysroot.is_empty() { "/" } else { sysroot.as_str() }
    ));
    let mut d = Daemon {
        sysroot,
        ini,
        mode: mode.clone(),
        logger,
        boost: None,
        top_app_last: String::new(),
        last_boost: None,
    };
    d.logger.info(&format!(
        "名称: {} 版本: {} 模式: {}",
        d.ini.get_or("meta", "name", "未知"),
        d.ini.get_or("meta", "configVersion", "?"),
        mode
    ));
    // 初始化 top-app 基线，避免启动时误触发 LaunchBoost
    d.top_app_last = fs::read_to_string(d.p("/dev/cpuset/top-app/tasks"))
        .or_else(|_| fs::read_to_string(d.p("/dev/cpuset/top-app/cgroup.procs")))
        .unwrap_or_default();
    let cluster_desc = d
        .clusters()
        .iter()
        .map(|c| format!("{}:policy{}", c.name, c.policy))
        .collect::<Vec<_>>()
        .join(", ");
    d.logger
        .info(&format!("识别到簇: {}", if cluster_desc.is_empty() { "无（检查 [CoreFramework]）" } else { cluster_desc.as_str() }));
    d.logger.info(&format!(
        "功能开关: EasScheduler={} cpuset={} LoadBalancing={} AdjIOScheduler={} CpuIdle={} AffintySetter={} LaunchBoost={}",
        d.ini.get_bool("function", "EasScheduler", true),
        d.ini.get_bool("function", "cpuset", true),
        d.ini.get_bool("function", "LoadBalancing", true),
        d.ini.get_bool("function", "AdjIOScheduler", true),
        d.ini.get_bool("function", "CpuIdleScaling_Governor", true),
        d.ini.get_bool("function", "AffintySetter", true),
        d.ini.get_bool("function", "LaunchBoost", false),
    ));
    d.apply_globals();
    d.apply_mode(&mode);

    let mut watch = Watch::new(&sd);
    let mut last_poll = Instant::now();
    loop {
        watch.wait(100);
        let (mode_changed, ini_changed) = watch.poll_changes(&sd);
        if mode_changed || ini_changed {
            let mut reload_mode = false;
            if ini_changed {
                if let Some(new_ini) = read_ini(&sd) {
                    if new_ini.raw != d.ini.raw {
                        d.ini = new_ini;
                        d.logger.level = Level::parse(&d.ini.get_or("meta", "loglevel", "INFO"));
                        d.logger.info("配置已重新加载（config.ini）");
                        // 配置变化：取消旧 Boost，重新应用全局与当前模式
                        d.boost = None;
                        d.apply_globals();
                        reload_mode = true;
                    }
                }
            }
            if mode_changed || reload_mode {
                let new_mode = read_mode(&sd);
                if new_mode != d.mode || reload_mode {
                    // 模式变化时取消旧 Boost，避免旧档位上限被写回
                    if new_mode != d.mode {
                        d.boost = None;
                        d.mode = new_mode.clone();
                    }
                    d.apply_mode(&new_mode);
                }
            }
        }
        // mtime 轮询兜底（FUSE/inotify 偶发不触发）
        if last_poll.elapsed() >= Duration::from_secs(1) {
            last_poll = Instant::now();
            let (m, i) = watch.poll_changes(&sd);
            if m || i {
                if i {
                    if let Some(new_ini) = read_ini(&sd) {
                        if new_ini.raw != d.ini.raw {
                            d.ini = new_ini;
                            d.logger.info("配置已重新加载（轮询）");
                            d.boost = None;
                            d.apply_globals();
                            d.apply_mode(&d.mode.clone());
                        }
                    }
                }
                if m {
                    let new_mode = read_mode(&sd);
                    if new_mode != d.mode {
                        d.boost = None;
                        d.mode = new_mode.clone();
                        d.apply_mode(&new_mode);
                    }
                }
            }
        }
        d.poll_boost();
    }
}
