# G_CTS 项目说明

G_CTS 是面向 Android root 环境的 CPU 调度模块，基于 [MoWei 公开的 CpuTurboScheduler](https://github.com/MoWei-2077/MW_CpuTurboScheduler) 二次开发。模块包含 SoC 配置、安装时设备校准、常驻调度守护进程、WebUI 与 Scene 模式接口。

> **重要说明：**调度配置是设备级起点，不代表所有同 SoC 机型经过了相同测试。系统内核、厂商策略、温度、负载、其他调度工具都会影响结果。模块不关闭厂商温控，不锁定 CPU 最低频率，也不承诺安装后必然省电或提升性能。

## 功能总览

| 功能 | 说明 |
|---|---|
| 四档模式 | `powersave`（省电）、`balance`（均衡）、`performance`（性能）、`fast`（极速），通过 `/data/powercfg.sh <mode>` 切换，写入 `$SD/config.txt` |
| 安装期校准 | 识别 SoC 并选择 `conf/*.ini`；读取真实 CPUFreq policy、CPU 映射、OPP、可用 governor；频率目标按真机 OPP 向下吸附；移除设备不存在的 policy 映射；不支持的 governor 回退 `schedutil` |
| 安装期能力探测 | 探测块设备队列 `scheduler`/`iostats`/`nomerges` 共同支持项、CPUIdle `available_governors` 与可写性；不满足的开关自动关闭并在 WebUI 隐藏 |
| 配置备份 | 安装/升级前备份旧 `config.ini`（保留最近 3 份 `config.ini.bak.*`）；WebUI 保存时保留 `config.ini.last` |
| 调度守护进程 | 预编译 `MW_CpuSpeedController` 监听 `config.txt`/`config.ini`，按当前档位写入 cpufreq 上限/下限/governor、uclamp、调速器参数、cpuset、EAS/CFS 参数、cgroup/stune、I/O、CPUIdle、UFS/网络开关等 |
| 功能开关（`[function]`） | `EasScheduler`、`cpuset`、`LoadBalancing`、`AdjIOScheduler`、`AffintySetter`、`CpuIdleScaling_Governor` 默认开启；`LaunchBoost` 自 v6.1.49 起默认关闭（可在 WebUI 调校→全局功能开启） |
| 启动加速 `LaunchBoost` | **默认关闭**（v6.1.49 起；开启后会在应用切换/亮屏时把当前档位各簇上限 ×`FreqMulti` 1.25 持续 `BoostRateMs`，可能与模式切换/息屏恢复竞争导致上限被旧值覆盖，故默认不启用）；需要时可在 WebUI 调校→全局功能开启 |
| 关键线程绑核 `AffintySetter` | 绑定系统/传感器关键进程线程，并把 `kswapd/logd/kcompactd/magiskd/zygiskd/init` 绑到 0-2 核；与其它绑核模块冲突时可在 WebUI 关闭 |
| 屏幕状态感知 | `vtools/screen_aware.sh`：息屏自动切 `powersave` 并记录原档位，亮屏恢复；尊重息屏期间手动切档；通话中保持当前档位、忽略亮灭屏；屏幕状态防抖 2 秒；息屏延迟 3 秒（防误触）；充电中/音频播放/导航时跳过；开关 `$SD/screen_aware.conf`（默认开启） |
| 接管前快照与还原 | `vtools/snapshot.sh`：每次开机守护进程启动前保存原始 sysfs 值到 `$SD/snapshot/sysfs.snap`；守护进程异常退出、服务退出/停止、卸载时还原；支持 `take/restore/status` 手动命令 |
| WebUI | 调度（当前模式只读显示、实时频率/上限、电量温度、采样曲线图表）、调校（四档参数编辑/全局功能）、日志（调度日志/服务日志切换、级别过滤、搜索、复制、清空）、设置（外观、备份恢复、出厂配置、配置校验与差异、快照查看/还原、诊断包导出、Rust/预编译守护进程切换、守护进程重启、附加功能）；模式切换由 Scene 接管 |
| Scene 接口 | 安装/开机部署 `/data/powercfg.sh` 与 `/data/powercfg.json`；Scene 通过 `state` 指向的 `config.txt` 读取当前档位，切档统一写入该文件；兼容 `pedestal`→`performance`、`auto`→`balance`、`igoned`（保持当前档位）别名；按应用接管档位由 Scene 完成（本模块不内置应用规则） |
| 开机看护 | `service.sh` 等待解锁后部署接口、采集快照、启动 2 个监听（屏幕感知/数据采样）、看护守护进程；异常退出先还原快照再切 `balance`，2–60 秒退避重试；日志 >256KB/1MB 自动轮转 |
| 旧版 GPU 兼容恢复 | 若发现旧版 `gpu_idle_timer.orig` / `gpu_freq.orig`，优先用旧 `/data/powercfg.sh`，否则用内置 `vtools/legacy_gpu_restore.sh` 恢复 KGSL 原值；仍失败则改名 `.orphaned` 保留并继续安装 |
| 数据采样 | `vtools/telemetry.sh`：默认开启，每 60 秒记录档位、各 policy 频率/上限/调速器、电量、温度与前台 uclamp 到 `$SD/telemetry/status.csv`（超 512KB 轮转）；支持 `sample / status / report` 手动命令；WebUI 可开关 |
| 系统参数补全 | `vtools/sys_tune.sh`：补齐守护进程无法写入的节点——I/O 队列（`read_ahead_kb=128`、`nr_requests=128`、`rq_affinity=2`、`nomerges=2`、`iostats=0`）、VM/内存（按 RAM 分档 `swappiness`/`dirty_ratio`/`dirty_background_ratio`/`extra_free_kbytes`/`watermark_scale_factor`）、WALT（`/proc/sys/walt` 存在时）、网络（可用 bbr 时切换、`tcp_fastopen=3`、`tcp_rmem`/`tcp_wmem`）、CPUIdle（performance/fast 禁用最深 idle state）；默认开启，配置 `$SD/sys_tune.conf`，已纳入 `snapshot.sh` |
| Rust 守护进程（可选） | `rust/MW_CpuSpeedController`（aarch64 静态 musl，源码 `daemon-rs/`）：兼容 config.ini/config.txt 全部现有键（四档 cpufreq/uclamp/ParamSched/cpuset/ufsClkGate/NetWorkOpt、EasScheduler、LoadBalancing、AdjIOScheduler、CpuIdle、AffintySetter、LaunchBoost）；相对预编译版改进：LaunchBoost 单线程定时器状态机（切换模式即取消旧 Boost，不再覆盖新档位上限）、sched_migration_cost_ns=500000、I/O scheduler 写所有支持队列、AffintySetter 绑实际小核簇（8G3 不再误绑大核）；WebUI 设置页可切换实现并自动重启，默认仍为预编译版 |
| KSU/Magisk 更新 | `module.prop` 的 `updateJson` 指向 Release 最新 `update.json` 资产（`releases/latest/download/update.json`）；KernelSU / Magisk 管理器读取 `versionCode`，发现新版本时在模块卡片「卸载」左侧显示「更新」按钮，点击直接下载并安装新包 |
| 只读 A/B 采样器 | `vtools/ab_sample.sh` 只读采集电量、温度、CPU policy 频率/上限/governor、thermal zone 与降频计数 |
| 不管理范围 | GPU 频率、GPU Boost、GPU 空闲计时器、GPU/CPU 场景协同、厂商温控；模式切换不触碰 GPU 参数 |

## 已实测设备

目前已实机测试的设备为：

| 设备 | SoC | 说明 |
|---|---|---|
| POCO F6 Pro | Snapdragon 8 Gen 2 | 已实机测试；具体结果会受系统版本、内核和温度策略影响。 |
| POCO F3 | Snapdragon 870 | 已实机测试。 |

“已实测”仅表示在这些设备上实际运行过模块，不代表所有档位、配置组合、应用工作负载或长期续航都有覆盖。需要查看实际运行表现时，可开启模块内置数据采样（`vtools/telemetry.sh`），采样文件位于 `$SD/telemetry/status.csv`。

## 安装和运行流程

1. 在支持的 root 模块管理器中刷入安装 ZIP。该 ZIP 是 root 模块包，不是普通 APK。安装器负责解包和默认权限；若安装失败，请保存管理器日志，确认是否出现 G_CTS 安装脚本的设备检测提示。
2. 安装器通过设备属性和硬件信息选择 `conf/*.ini` 配置。
3. 安装器检查真实 CPUFreq policy、CPU 核心映射、OPP 和 governor；频率目标会按设备频点校准。
4. 安装器探测块设备队列和 CPUIdle；不具备应用条件的设置会被关闭或标记为不可用。
5. 重启后 `service.sh` 等待 Android 用户存储可用，部署 Scene 接口；在守护进程首次应用配置前保存接管前原始状态快照（`vtools/snapshot.sh`），随后看护守护进程并运行屏幕状态感知（`vtools/screen_aware.sh`）；守护进程异常退出时先还原原始状态，再回退到 balance 并按退避间隔自动重试。
6. 用户通过 Scene（或直接执行 `/data/powercfg.sh <mode>`）选择四档之一；守护进程读取配置并应用其支持的 CPU/系统参数。息屏时屏幕状态感知会自动切到 powersave 并记录原档位，亮屏后恢复（见下文「屏幕状态感知与原始状态还原」）。

请在更新前备份现有配置。不要同时运行多个会改写相同 CPUFreq、cpuset 或 I/O 节点的调度工具，除非明确了解冲突关系。

## 模块更新检测（KernelSU / Magisk）

- **原理**：`module.prop` 中写入 `updateJson=<url>`（本模块为 `https://github.com/QGhostQ555/G_CTS/releases/latest/download/update.json`，即每次 Release 附带的最新 `update.json` 资产）。管理器（KernelSU / KernelSU Next / Magisk / APatch 等支持 `updateJson` 的管理器）读取该 JSON，用其中的 `versionCode` 与本机 `module.prop` 的 `versionCode` 比较：
  - 远端 `versionCode` 大于本机且 `zipUrl` 非空 → 模块卡片在「卸载」按钮左侧显示「更新」按钮，点击直接下载 `zipUrl` 并安装（与 Release 附件同一个包）；
  - 否则不显示更新按钮（已是最新或模块被禁用/停用/待移除时管理器也会跳过检查）。
- **`update.json` 字段**（仓库根目录 + 每个 Release 的 `update.json` 资产，随版本同步更新；`changelog.txt` 同步作为 Release 资产）：
  - `version`：显示版本号（如 `v6.1.47-Ghost`）
  - `versionCode`：整数，必须大于本机才会提示更新（如 `20261088`）
  - `zipUrl`：更新包下载地址（指向对应 Release 的 zip）
  - `changelog`：更新说明地址（Release 的 `changelog.txt` 资产，只写当前最新版本的更新内容；KSU 会拉取正文显示在更新确认弹窗中，因此不能用 GitHub Release 网页 HTML）
  - `homepage`：项目主页
- **为什么改用 GitHub Release 资产地址**：部分 KernelSU 版本（如 v1.0.x～v3.0.x）的模块更新检查使用带本地缓存的 OkHttp 且未设置 `noCache`；jsDelivr 对 `update.json` 返回 `Cache-Control: max-age=604800`（7 天），首次请求后会把旧版本号缓存 7 天，导致新版本发布后仍看不到「更新」按钮；`raw.githubusercontent.com` 又常超时/不可达。`https://github.com/QGhostQ555/G_CTS/releases/latest/download/update.json` 由 GitHub 302 跳转到当前最新 Release 的 `update.json` 资产，跳转响应为 `no-cache`，不会长期缓存，且随 Release 自动指向最新版本。仓库根目录的 `update.json` 与 jsDelivr 地址仍保持同步，兼容旧版本模块内已写入的 jsDelivr 地址（清理缓存或到期后可见）。
- **看不到「更新」按钮时排查**：
  1. 已安装模块版本号（`module.prop` 的 `versionCode`）是否低于远端 `update.json` 的 `versionCode`；
  2. 模块是否处于启用状态（被禁用/待卸载/待重启更新时管理器不检查）；
  3. 管理器设置里是否开启「检查模块更新」（KernelSU 设置 → 检查模块更新，默认开启）；
  4. 清除管理器应用缓存后重新进入模块页或下拉刷新（旧版管理器会缓存 jsDelivr 响应 7 天）；
  5. 手机能否访问 `updateJson` 地址（浏览器打开应返回 JSON）；
  6. 若当前安装的是 v6.1.46 及更早版本，其 `module.prop` 里仍是 jsDelivr 地址，被缓存时先手动刷入一次新包，之后即可用新地址自动检测。
- **更新安装**：管理器会下载 zip 并调用模块安装器；安装器会备份旧 `config.ini`（保留最近 3 份）、归档旧 `service.log` 为 `service.log.old`，重启后生效。
- WebUI 不再内置检查更新/下载页功能，更新统一由 KSU/Magisk 管理器处理。

## WebUI 界面和交互逻辑

### 页面导航

| 页面 | 内容 |
|---|---|
| 调度 | SoC/设备信息、当前模式（只读，随 Scene 切档自动刷新）、各 policy 实时频率与系统允许上限，以及设备能提供的电池和温度信息。 |
| 调校 | 分为“模式参数”和“全局功能”。模式参数针对选中的档位；全局功能配置跨档位设置。 |
| 日志 | 查看守护进程日志，提供页面上显示的日志操作。 |
| 设置 | 外观、配置备份/恢复、恢复默认值、守护进程重启、附加功能开关（屏幕状态感知/数据采样）与关于信息。 |

### 模式显示与调校

- WebUI **不再提供切换当前模式的入口**；当前模式由 Scene 通过 `/data/powercfg.sh <mode>` 接管，WebUI 每 5 秒轮询 `config.txt` 与 sysfs，自动刷新「当前模式」和「系统允许上限」。
- 支持的模式：`powersave`、`balance`、`performance`、`fast`；Scene 兼容别名 `pedestal → performance`、`auto → balance`、`igoned`（保持当前档位）、`init`。
- **调校页**：四档为 4 列等宽网格（图标 + 名称，右上角圆点标记当前生效档位），用于选择要编辑参数的档位；不再有「设为当前模式」按钮，编辑保存后由守护进程应用到该档配置。
- 模式切换后可在首页「实时频率」查看当前频率与系统允许上限；若上限与所选档位不一致，请查看服务日志确认守护进程是否运行、配置是否被外部工具覆盖。

### 参数编辑和保存

- 频率/数值条用于显示当前值；点击后通过弹出选项选择，不需要拖动滑条。
- 编辑后出现未保存提示和“保存并应用”操作；也可放弃更改。
- 保存会写入 `config.ini`，保留上次版本为 `config.ini.last`，然后通过 `restart.sh` 请求开机服务重启守护进程，并确认新进程已运行。
- 保存前按当前设备能力校验 I/O、队列优化和 CPUIdle；不支持的值不会允许通过 UI 保存。
- 不在 KernelSU 环境运行时，`demo.js` 提供桌面演示数据。**演示模式不会连接手机、不会写入配置，也不能证明真机能力。**

## 参数配置说明

安装后的活动配置位于 `/sdcard/Android/MW_CpuSpeedController/config.ini`；当前档位单独存储于同目录的 `config.txt`。`conf/` 中是每个 SoC 的默认模板，安装器可能根据设备实测接口进行校准或关闭不支持功能。

| 段 / 参数 | 作用、单位与注意事项 |
|---|---|
| `[meta]` | `name` 为配置显示名称；`configVersion` 必须与预编译守护进程读取的 schema 兼容；`loglevel` 控制日志等级。 |
| `[function]` | 全局功能开关，如 `EasScheduler`、`cpuset`、`LoadBalancing`、`AdjIOScheduler`、`LaunchBoost`、`AffintySetter` 和 `CpuIdleScaling_Governor`。 |
| `[CoreFramework]` | `SmallCorePath`、`MediumCorePath`、`BigCorePath`、`SuperBigCorePath` 将逻辑簇映射到 kernel CPUFreq policy 编号。policy 编号不是固定 SoC 规格，安装时会检查实际目录。 |
| `[powersave]` / `[balance]` / `[performance]` / `[fast]` | 每档的 CPU governor 与频率上下限、uclamp、governor 参数及 UFS/网络选项。 |
| `*CoreMaxFreq` | CPU policy 频率上限，单位 kHz。若能读到 OPP 列表，安装器将目标向下吸附至可用频点；极速档使用最高可读频点。 |
| `*CoreMinFreq` | CPU policy 频率下限，单位 kHz；`0` 表示不设置下限。默认配置不锁最低频。 |
| `UclampTopAppMin/Max`、`UclampForeGroundMin/Max`、`UclampBackGroundMin/Max` | 前台应用、前台组、后台组的 utilization clamp 边界，配置使用 0–100 数值。`UclampTopApplatency_sensitive` 是前台延迟敏感标志（0/1），具体支持由内核决定。 |
| `[ParamSchedPath]` 与 `ParamSched1`–`ParamSched12` | `ParamSchedPathN` 把编号参数映射到 governor 参数名；对应模式里的 `ParamSchedN` 是写入值。节点必须由当前 policy/governor 导出。`up_rate_limit_us`、`down_rate_limit_us` 的单位为 µs。 |
| `[Cpuset]` | `top_app`、`foreground`、`restricted`、`system_background`、`background` 的 CPU 列表，使用 Linux cpulist 格式，如 `0-3,6`。v6.1.38 起按簇拓扑生成：`foreground` 3 簇及以上为 0-6（4+4 双簇为 0-7）；`restricted`/`system_background` 为小核簇（4+3+1/4+4 为 0-3，6 小核为 0-5，8G2 为 0-2/0-2，8G3 为 0-1/0-1）；`background` 为 0-2（8G3 为 0-1）。受设备实际 CPU 数和系统 cpuset 限制。 |
| `[IO_Settings] Scheduler` | 对块设备队列选择 I/O scheduler。v6.1.38 起模板为 `none`（UFS + blk-mq 低开销），安装时按 `none > noop > mq-deadline > kyber > bfq > deadline > cfq` 选各队列共同支持的第一项。 |
| `[IO_Settings] IO_optimization` | 守护进程的 I/O 队列调优开关。要求所有目标队列的 `iostats`、`nomerges` 节点及 scheduler 检查具备支持条件。 |
| `[CpuIdle] current_governor` | 请求的 CPUIdle governor（骁龙 `qcom-cpu-lpm`、联发科 `menu`）。安装器按 `配置值 → qcom-cpu-lpm → menu → teo` 回退，选中可用项并回写配置；全部不可用才关闭开关。 |
| `[LaunchBoost] BoostRateMs` | 启动加速时长，毫秒（v6.1.39 起 31 个配置统一为 1200）。 |
| `[LaunchBoost] FreqMulti` | 启动加速频率倍数，实际生效范围取决于守护进程实现与设备 policy。 |
| `[LaunchBoost] UclampTopAppBoostMin` | 启动加速期间前台应用的 uclamp 下限，0–100 配置刻度。 |
| `ufsClkGate` / `NetWorkOpt` | 模式级 UFS 时钟门控和网络优化布尔值。当前 31 个配置统一为 省电/均衡 `ufsClkGate=true`、性能/极速 `false`；`NetWorkOpt` 仅极速为 `true`。 |
| `ParamSchedPath3/4` | `hispeed_load`：10 个 walt 配置 92/86/76/66，其余 schedutil 配置 95/90/80/70；`pl`（仅 walt 配置，0/1/1/1）；节点不存在时守护进程写入失败跳过。 |
| `[function] LaunchBoost` / `AffintySetter` / `CpuIdleScaling_Governor` / `EasScheduler` | `LaunchBoost` 当前 31 个配置均为 `false`（默认关闭，避免与模式切换竞争）；`AffintySetter` 仅 SDM8G3 为 `false`（8G3 小核只有 cpu0-1，守护进程固定绑 0-2 会包含一个大核），其余 30 个配置为 `true`；其余功能开关均为 `true`。 |
| `[EasSchedulerValue]` | 31 个配置统一 `sched_min_granularity_ns=2000000`、`sched_wakeup_granularity_ns=1500000`、`sched_nr_migrate=32`、`sched_schedstats=0`；`sched_migration_cost_ns` 由二进制硬编码，无法配置。 |
| `[CoreAllocation] cpusetCore` | 按拓扑校准为第二簇起点（4+3+1/4+4 为 4-7，6+2 为 6-7，8G2 为 3-7，8G3 为 2-7）；`cpuctlUclampBoostMin/Max` 统一 0/80；`sparePlan` 统一 `false`（语义未文档化，保守关闭）。 |
**不要把一个机型的 policy 编号、devfreq 路径、governor 参数或 OPP 值直接套到另一台手机。** sysfs 节点可写仅代表具备尝试条件，不代表 SELinux、驱动或守护进程接受该值。

## 四档档位详解（v6.1.36 统一模板）

频率上限决定调速器可请求的最高范围；uclamp 影响调度器看到的任务利用率边界；cpuset 限定任务可运行的 CPU 集合。三者作用不同，不能把某个数值单独解释成整机功耗或流畅度结论。

### 四档参数模板

| 参数 | 省电 `powersave` | 均衡 `balance` | 性能 `performance` | 极速 `fast` |
|---|---|---|---|---|
| 适用场景 | 待机/轻度使用/息屏自动切换 | 日常默认 | 重载/短时性能/游戏 | 游戏/跑分/需要全部性能 |
| `scaling_governor` | 按 SoC：`walt`（较新骁龙）或 `schedutil`（其余/MTK），安装器校验回退 | 同左 | 同左 | 同左 |
| `*CoreMaxFreq` | 各簇约 68% 峰值（按 SoC 目标，见下表；安装器吸附到真机 OPP） | 约 80% 峰值 | 约 92% 峰值（8G2 等有 mdocs 数据的机型按甜点/边际能效微调） | 各实际 policy 最高可读 OPP（安装器校准） |
| `*CoreMinFreq` | `0`（不锁最低频） | `0` | `0` | `0` |
| `UclampTopAppMin/Max`（分机型） | 0–90（全机型） | S 级 20–100（8G2 25–100）/ A 级 15–100 / B 级 8–100 | S 级 30–100（8G2 35–100）/ A 级 25–100 / B 级 15–100 | 100–100 |
| `UclampTopApplatency_sensitive` | 0 | 1 | 1 | 1 |
| `UclampForeGroundMin/Max`（分机型） | 0–50 | 0–55（全机型） | S 级 0–75（8G2 0–80）/ A 级 0–70 / B 级 0–65 | 0–100 |
| `UclampBackGroundMin/Max`（分机型） | 0–15 | S/A 级 0–25 / B 级 0–30 | 0–35 | 0–100 |
| `ParamSched` 升频间隔 / 降频间隔 | 1500 / 1000 µs | 500 / 3000 µs | 0 / 6000 µs | 0 / 12000 µs |
| `ParamSchedPath3 = hispeed_load` | walt 92 / 其余 95 | walt 86 / 其余 90 | walt 76 / 其余 80 | walt 66 / 其余 70 |
| `ParamSchedPath4 = pl`（仅 walt 配置） | 0 | 1 | 1 | 1 |
| `ufsClkGate` | true | true | false | false |
| `NetWorkOpt` | false | false | false | true |
| `LaunchBoost`（全局，分机型） | 默认关闭；开启后应用切换时短暂 ×1.25 上限；时长 S 级 1000 ms / A 级 1200 ms / B 级 1500 ms；`UclampTopAppBoostMin` S 级 25 / 其余 20 | 同左 | 同左 | 同左 |

> 说明：`ParamSchedPath1/2` 在不同配置中 `up_rate_limit_us` / `down_rate_limit_us` 的顺序可能不同（MTK 系为 Path1=down、Path2=up），以各 conf 实际映射为准；上表按语义（升/降）列出，SDM8G2 的 rate_limit 特例已统一为标准模板。分机型等级：**S 级** = SDM8G2/8G3/8Elite、MTK9200/9200+/9300+/9400+；**A 级** = SDM8G1/8G1+/888/7G3/7G3+/7G2+/865/870、MTK9000/8400Ultra/8300/8300Ultra；**B 级** = 其余 12 个配置。`EasSchedulerValue`：全部 31 个配置统一 `sched_min_granularity_ns=2000000`、`sched_wakeup_granularity_ns=1500000`、`sched_nr_migrate=32`、`sched_schedstats=0`。`CpuIdle.current_governor`：骁龙配置 `qcom-cpu-lpm`，联发科配置 `menu`，安装器按 `available_governors` 回退校验。

### 各 SoC 四档频率上限（kHz，设计目标；安装器按真机 OPP 向下吸附）

簇顺序：`S=Small / M=Medium / B=Big / SB=SuperBig`，括号内为 policy 号。`MTK8100`/`MTK1100` 为 2 簇（S=p0、B=p4）。

| 配置 | 簇映射 | 省电 | 均衡 | 性能 | 极速 |
|---|---|---|---|---|---|
| MTK1080 | S=p0,B=p6 | 1360000/1800000 | 1600000/2000000 | 1840000/2400000 | 2000000/2600000 |
| MTK1100 | S=p0,B=p4 | 1360000/1740000 | 1600000/1985000 | 1800000/2354000 | 2000000/2600000 |
| MTK1200 | S=p0,M=p4,B=p7 | 1360000/1855000/1820000 | 1600000/2200000/2463000 | 1840000/2392000/2713000 | 2000000/2600000/3000000 |
| MTK720 | S=p0,B=p6 | 1500000/1418000 | 1750000/1650000 | 1840000/2118000 | 2000000/2400000 |
| MTK8100 | S=p0,B=p4 | 1400000/1600000 | 1600000/2280000 | 1840000/2600000 | 2000000/2850000 |
| MTK8200 | S=p0,M=p4,B=p7 | 1360000/2050000/2000000 | 1600000/2450000/2550000 | 1840000/2750000/2750000 | 2000000/3000000/3100000 |
| MTK8300 | S=p0,M=p4,B=p7 | 1496000/2176000/2300000 | 1800000/2620000/2500000 | 2000000/2660000/2700000 | 2200000/3200000/3350000 |
| MTK8300Ultra | S=p0,M=p4,B=p7 | 1496000/2176000/2300000 | 1800000/2620000/2500000 | 2000000/2660000/2700000 | 2200000/3200000/3350000 |
| MTK8400Ultra | S=p0,M=p4,B=p7 | 1428000/2100000/2200000 | 1680000/2400000/2500000 | 1932000/2800000/3000000 | 2100000/3000000/3250000 |
| MTK9000 | S=p0,M=p4,B=p7 | 1224000/1700000/1700000 | 1440000/2100000/2050000 | 1656000/2350000/2600000 | 1800000/2850000/3050000 |
| MTK9200 | S=p0,M=p4,B=p7 | 1224000/1700000/1700000 | 1440000/2200000/2100000 | 1656000/2600000/2800000 | 1800000/2850000/3050000 |
| MTK9200+ | S=p0,M=p4,B=p7 | 1360000/2100000/2000000 | 1600000/2400000/2300000 | 1840000/2700000/3000000 | 2000000/3000000/3350000 |
| MTK9300+ | S=p0,M=p4,B=p7 | 1360000/2000000/2200000 | 1600000/2300000/2600000 | 1840000/2700000/3128000 | 2000000/2850000/3400000 |
| MTK9400+ | S=p0,M=p4,B=p7 | 1632000/2300000/2400000 | 1920000/2600000/2600000 | 2208000/3000000/3300000 | 2400000/3300000/3730000 |
| MTKG99 | S=p0,B=p6 | 1360000/1496000 | 1600000/1800000 | 1840000/2000000 | 2000000/2200000 |
| SDM660 | M=p0,B=p4 | 1235000/1391000 | 1530000/1766000 | 1751000/2031000 | 1843200/2208000 |
| SDM750G | M=p0,B=p6 | 1227000/1501000 | 1444000/1766000 | 1660000/2031000 | 1804800/2208000 |
| SDM765G | S=p0,M=p6,B=p7 | 1516800/1728000/1766400 | 1516800/1728000/2016000 | 1715000/2031000/2232000 | 1804800/2208000/2400000 |
| SDM7G2+ | S=p0,M=p4,B=p7 | 1227000/1697000/1985000 | 1444000/2112000/2476800 | 1660000/2342400/2707200 | 1804800/2496000/2918400 |
| SDM7G3 | S=p0,M=p4,B=p7 | 1227000/1645000/1776000 | 1444000/1935000/2089000 | 1660000/2226000/2402000 | 1804800/2419200/2611200 |
| SDM7G3+ | S=p0,M=p3,B=p7 | 1293000/1824000/1900800 | 1521000/2073600/2150400 | 1749000/2402000/2579000 | 1900800/2611200/2803200 |
| SDM7sG2 | S=p0,M=p4 | 1332000/1632000 | 1567000/1920000 | 1802000/2208000 | 1958400/2400000 |
| SDM855 | S=p0,M=p4,B=p7 | 1160000/1708000/1612000 | 1428000/1920000/2131000 | 1606000/2227000/2419000 | 1785000/2419000/2841000 |
| SDM865 | S=p0,M=p4,B=p7 | 1420800/1766400/1708800 | 1804800/1958400/2073600 | 1804800/2246400/2457600 | 1804800/2419200/2841600 |
| SDM870 | S=p0,M=p4,B=p7 | 1420800/1766400/1708800 | 1804800/1958400/2073600 | 1804800/2246400/2457600 | 1804800/2419200/3187200 |
| SDM888 | S=p0,M=p4,B=p7 | 1444000/1766000/1887000 | 1624000/1766000/2157000 | 1715000/2177000/2546000 | 1804800/2419200/2995200 |
| SDM8Elite | M=p0,B=p6 | 1943000/2160000 | 2402000/2592000 | 3072000/3513600 | 3532800/4320000 |
| SDM8G1 | S=p0,M=p4,B=p7 | 1214000/1697000/1932000 | 1428000/1997000/2342400 | 1643000/2342400/2649600 | 1785600/2496000/2995200 |
| SDM8G1+ | S=p0,M=p4,B=p7 | 1371000/1867000/2112000 | 1613000/2196000/2457600 | 1855000/2572800/2860800 | 2016000/2745600/3187200 |
| SDM8G2 | S=p0,M=p3,B=p5,SB=p7 | 1351000/1542000/1542000/1562000 | 1794000/2046000/2046000/1721000 | 2016000/2327000/2327000/2167000 | 2016000/2803200/2803200/3187200 |
| SDM8G3 | S=p0,M=p2,B=p5,SB=p7 | 1459200/1920000/1862400/2169600 | 1804800/2342400/2188000/2246000 | 2035200/2899200/2764800/2956800 | 2265600/3148800/2956800/3302400 |

> 频率选点依据：SDM8G2/SDM660/SDM8G3/SDM888/SDM765G/SDM855/SDM8Elite 参考 `F://CHIRI//mdocs` 的频点-功耗/甜点数据；其余无 mdocs 数据的配置按文档比例带（省电约 68%、均衡约 80%、性能约 92%）归一；SDM7G3 按真实 7 Gen 3 规格（1×2.63G + 3×2.4G + 4×1.8G）修正。详细分析见 `DEEP_RESEARCH.md` 与 `SOC_OPTIMIZATION.md`。

CPU 的动态功耗受电压、频率、活动因子、芯片漏电和任务耗时共同影响。屏幕、GPU、存储、无线电或系统温控可能主导体验和耗电；降低 CPU 上限不保证整机一定省电，极速也不代表每项任务都更快。比较档位时可参考模块内置数据采样（`vtools/telemetry.sh`）记录的实际频率、温度、电量与帧率。

## 屏幕状态感知与原始状态还原

这两项由开机服务 `service.sh` 协调的外围脚本实现，不修改预编译守护进程二进制。

### 屏幕状态感知（`vtools/screen_aware.sh`）

- 默认开启：息屏时若当前档位不是 `powersave`，记录原档位后切到 `powersave`；亮屏时恢复原档位。
- 息屏前已是 `powersave` 时不会重复切换，亮屏后保持 `powersave`。
- 息屏期间用户手动换过档（包括手动切回 `powersave`，以 `config.txt` 内容/修改时间判断）时，亮屏不再覆盖用户选择，只在 `service.log` 留一行 `[screen]` 记录。
- 通话中（`skip_in_call=true`，默认开）：检测到通话（`dumpsys telephony.registry` 的 `mCallState=2`，双卡任一卡为 2 即算；无该字段时回退 `dumpsys audio` 的 `MODE_IN_CALL`）期间忽略屏幕亮灭，保持当前档位不变，避免打电话时息屏/亮屏反复切档；进入通话时若此前已因息屏切到 `powersave`，先恢复一次原档位；通话结束后再按当前亮灭屏重新同步。
- 防抖（`debounce_sec=2`，默认 2 秒）：新屏幕状态需持续稳定达到该秒数才执行切档，过滤短暂抖动；设为 0 关闭防抖。
- 息屏延迟（`off_delay_sec=3`，默认 3 秒，0 关闭）：确认息屏后需持续息屏该秒数才切省电，期间亮屏则取消，防误触/瞬时息屏。
- 跳过条件（默认开启）：充电中不切省电（`skip_when_charging=true`）；检测到音频播放（`dumpsys audio` 有 `state:started`）跳过（`skip_media=true`）；前台为常见导航应用（高德/百度/Google Maps/腾讯地图/Waze 等）跳过（`skip_navigation=true`）。
- 开关文件：`/sdcard/Android/MW_CpuSpeedController/screen_aware.conf`，首次运行自动生成，内容 `enabled=true`、`skip_in_call=true`、`debounce_sec=2`、`off_delay_sec=3`、`skip_when_charging=true`、`skip_media=true`、`skip_navigation=true`；改为 `false` 即关闭，每轮重新读取，改完约 1 秒内生效，无需重启。
- 状态文件：`screen_state.last`（上次判定的亮/灭屏）、`screen_prev_mode`（`原档位|记录时间戳`，仅息屏期间存在）、`screen_call.active`（`1|上次检测时间戳`，仅通话期间存在）、`screen_state.pending`（防抖中的候选状态与起始时间戳）、`screen_aware.pid`。
- 检测口径：优先读 `debug.tracing.screen_state`（`2` = 亮屏，`1/3/4` = 灭屏/Doze）；属性缺失或为 `0` 时回退扫描背光 `brightness` 节点；都读不到按亮屏处理，避免误进省电。
- 日志：写入 `service.log`，行首带 `[screen]` 前缀。手动查看：`sh /data/adb/modules/MW_CpuTurboScheduler/vtools/screen_aware.sh status`。
- WebUI：设置页「附加功能」卡片提供屏幕状态感知开关（直接写 `screen_aware.conf`，立即生效）和监听状态；日志页可切换到「服务日志」查看 `[screen]` 记录；息屏自动省电期间首页会提示亮屏后将恢复的档位。
- 开机服务退出/被停止时会一并结束该守护循环；`restart.sh` 的独立启动回退路径也会补启它。

### Rust 守护进程（`rust/MW_CpuSpeedController`，可选实验）

- 源码位于仓库 `daemon-rs/`（Rust 2021，仅依赖 `libc`，静态 musl 交叉编译，产物约 400 KB，进程名同为 `MW_CpuSpeedController`）。
- 兼容当前 `config.ini` / `config.txt` 全部配置键：四档 `scaling_governor` / `Scaling Min/Max`、uclamp（top-app/foreground/background + latency_sensitive）、`ParamSched1..12`（按调速器子目录写入，回退 policy 根目录）、`ufsClkGate`、`NetWorkOpt`；全局 `EasScheduler`、`cpuset`、`LoadBalancing`、`AdjIOScheduler`、`CpuIdleScaling_Governor`、`AffintySetter`、`LaunchBoost`（含 `cpuctlUclampBoostMin/Max`）。
- 相对预编译版的改进（参考 CHIRI）：
  1. **LaunchBoost 状态机**：升频/恢复在同一事件循环内由定时器驱动，模式切换时取消旧 Boost，不再出现「旧档位上限写回」；
  2. `sched_migration_cost_ns=500000`（内核默认 0.5ms，避免原二进制疑似 5ms 的迁移迟缓），新内核回退 `/sys/kernel/debug/sched/*`；
  3. I/O scheduler 写入所有支持目标调度器的块设备队列（不再硬编码 `sda`）；
  4. AffintySetter 绑定到实际小核簇（首个 policy 的 `related_cpus`），SDM8G3 不再把系统线程绑到含大核的 0-2；
  5. CPUIdle governor 仅在 `available_governors` 支持时写入。
- 切换方式：WebUI → 设置 → 配置 → 「Rust 守护进程（实验）」开关，写入 `$SD/daemon.impl`（`rust` / `prebuilt`）并自动重启守护进程；`service.sh`/`restart.sh` 按该文件选择二进制，Rust 二进制缺失时自动回退预编译版。默认仍为 `prebuilt`，便于先对比验证。
- 手动切换：`echo rust > /sdcard/Android/MW_CpuSpeedController/daemon.impl` 后执行 `sh /data/adb/modules/MW_CpuTurboScheduler/vtools/restart.sh`；切回 `prebuilt` 同理。
- **日志与排查（v6.2.1+）**：Rust 守护进程日志写入 `$SD/log.txt`（WebUI → 日志 → 调度日志）：
  - `INFO`：启动信息（版本/pid/路径）、识别到的簇、功能开关、每次模式切换逐簇输出「上限/调速器 成功|失败」；
  - `WARNING`：任何节点写入失败都会记录路径、值与 errno（不再只在 DEBUG 隐藏）；`DEBUG`（WebUI 日志级别设为 DEBUG）记录每个节点写入明细；
  - `$SD/daemon.stderr.log`：Rust 进程 stdout/stderr（启动失败/panic 会落在这里）。
  - 写入改为 `O_WRONLY` 原始 open（不带 O_CREAT/O_TRUNC），失败若为 EACCES/EPERM/EROFS 会临时 `chmod 0644` 重试并恢复原权限，兼容部分 0444 sysfs 节点。
  - 诊断命令：`/data/adb/modules/MW_CpuTurboScheduler/rust/MW_CpuSpeedController --check`（root 执行），输出 config.txt 模式、config.ini 字节数、各簇 policy 目录/配置上限/实际上限/配置与当前 governor、关键节点是否存在，不写任何节点。
- 未覆盖：预编译二进制里未文档化的厂商硬编码优化（kgsl/game_opt/migt 等节点）不在 Rust 版内；`CoreAllocation` 的 `sparePlan`/`cpusetCore` 语义未文档化，暂不生效。
- **v0.2.0 新增（v6.3.0 模块）**：
  - 可配置 CFS/EEVDF：`[EasSchedulerValue]` 新增 `sched_latency_ns`/`sched_migration_cost_ns`/`sched_util_clamp_min/max`/`sched_base_slice`，各档 section 同名键可覆盖（默认已写入 31 个 conf：省电 8ms/768/3ms，极速 4ms/1024/2ms）；`sched_base_slice` 依次尝试 `/proc/sys/kernel/sched_base_slice` 与 `/sys/kernel/debug/sched/base_slice_ns`。
  - LaunchBoost 可配置：`Trigger`（`top-app,touch,unlock`）、`BoostMinFreq`、`UclampTopAppBoostMax`、`CooldownMs`、`Modes`（按档位启用）、`Whitelist`/`Blacklist`（按 top-app 进程 cmdline 匹配）；触摸通过 `/dev/input/event*` 读取，解锁通过背光亮度 0→>0 检测。
  - 状态 JSON：`$SD/daemon.status`（impl/version/pid/mode/boost_active/last_apply/last_error/warnings/clusters 的 config_max+actual_max+governor），`--check` 也会打印。
  - AffintySetter 白名单：`$SD/affinity.conf`（默认 kswapd/kcompactd/logd/magiskd/zygiskd/init/sensors/android.hardware.sensors，支持逗号与 `*` 前缀）。
  - 配置校验：`schema.tsv` 为唯一 schema（Rust 内嵌 + WebUI 读取），未知键/布尔非法/数值越界/频率不在本机 OPP 均 WARN 并计入 `daemon.status`。
  - 事件驱动：netlink proc connector 订阅进程事件，配合 top-app 变化触发；失败自动回退 100ms 轮询。

### 系统参数补全（`vtools/sys_tune.sh`）

- 默认开启；配置 `$SD/sys_tune.conf`：`enabled`、`io`、`vm`、`walt`、`net`、`cpuidle`（默认全 `true`），WebUI 设置页可开关（下次切档/开机生效）。
- **I/O 队列**：遍历 `/sys/block/*/queue` 写入 `read_ahead_kb=128`、`nr_requests=128`、`rq_affinity=2`、`nomerges=2`、`iostats=0`（节点不存在/不可写自动跳过）。
- **VM/内存（按 RAM 分档）**：≤6GB → `swappiness=100`、`dirty_ratio=20`、`dirty_background_ratio=10`、`extra_free_kbytes=8192`、`watermark_scale_factor=100`；8GB 档 → `80/20/5/12288/100`；12GB+ → `60/20/5/16384/150`。
- **WALT**：仅 `/proc/sys/walt` 存在时写入 `sched_ravg_window=20000000`、`sched_init_task_load=10`、`sched_upmigrate=95`、`sched_downmigrate=85`。
- **网络**：`tcp_available_congestion_control` 含 `bbr` 时切 `tcp_congestion_control=bbr`；`tcp_fastopen=3`；`tcp_rmem="4096 131072 8388608"`、`tcp_wmem="4096 65536 4194304"`。
- **CPUIdle**：`performance`/`fast` 档禁用每 CPU 最深 idle state（`cpuidle/state*/disable=1`），`powersave`/`balance` 恢复启用。
- 应用时机：`service.sh` 在开机快照采集**之后**调用一次；`powercfg.sh` 切档时（仅当本次开机快照已存在）后台再应用；`restart.sh` 回退路径也会补一次。所有节点已纳入 `snapshot.sh`，卸载/异常退出可还原。
- 手动命令：`sh /data/adb/modules/MW_CpuTurboScheduler/vtools/sys_tune.sh status` / `apply [mode]`。
- **按档位覆盖（v6.3.0）**：`$SD/sys_tune.conf` 任意键前加 `<mode>.`（如 `powersave.read_ahead_kb=64`、`fast.sched_ravg_window=10000000`、`performance.cpuidle_disable_states=1`）即可按档位覆盖 WALT/VM/IO/网络/CPUIdle 参数；`cpuidle_disable_states` 控制禁用最深 idle state 的数量（默认 performance/fast=1）。

### 数据采样（`vtools/telemetry.sh`）

- 默认开启；配置 `$SD/telemetry.conf`：`enabled=true`、`interval=60`（5–3600 秒）、`max_kb=512`（CSV 超过后轮转为 `status.csv.1`）。
- 输出 `$SD/telemetry/status.csv`，表头固定 16 列：
  `time,epoch,mode,capacity,battery_temp,status,p0,p1,p2,p3,p4,p5,p6,p7,top_uclamp_min,top_uclamp_max`
  其中 `pN` 为 `当前频率/上限/调速器`（如 `1555200/1785600/walt`），节点不存在留空。
- 手动命令：`telemetry.sh sample`（立即采样一条）、`telemetry.sh status`（启用/间隔/样本数/文件大小/最后采样）、`telemetry.sh report`（按档位汇总平均电量、平均/最高温度与各 policy 平均当前/上限频率）。
- WebUI 设置页「附加功能」提供开关与状态（监听、样本数、文件大小、最近采样时间）。

**档位控制优先级**：用户手动切档 > 屏幕状态感知（息屏自动省电、亮屏恢复；通话中保持当前档位）。各脚本通过状态文件与 `config.txt` 修改时间互相让权。按应用切档由 Scene 等外部工具通过 `/data/powercfg.sh` 接管。

### 接管前快照与异常/卸载还原（`vtools/snapshot.sh`）

- 快照时机：`service.sh` 在每次开机首次启动守护进程前调用 `snapshot.sh take`，把当时的原始 sysfs 值保存到 `/sdcard/Android/MW_CpuSpeedController/snapshot/sysfs.snap`；同一 `boot_id` 已存在快照时保留原快照（`--force` 可强制重取）。
- 快照范围：各 CPUFreq policy 的 `scaling_max_freq` / `scaling_min_freq` / `scaling_governor` 与 `walt` / `schedutil` 的 `up_rate_limit_us` / `down_rate_limit_us`、`cpu*/cpufreq/scaling_min_freq_limit`；`/dev/cpuctl` 三组及根组的 `cpu.uclamp.min/max`、`latency_sensitive`、`cpu.shares`；`/dev/stune` 对应节点；`/dev/cpuset` 各分组 `cpus`；`/proc/sys/kernel/sched_*`（含 `sched_energy_aware`、`sched_migration_cost_ns`）、`/proc/sys/net/busy_read`、`cpu/eas/enable`、`cpuidle/current_governor`；各块设备队列的 `scheduler`（记录当前生效项）、`iostats`、`nomerges`。
- 还原时机：① 守护进程异常退出时（还原后再切 balance 并重试）；② 开机服务退出/被停止时（含模块更新、被管理器停止）；③ 卸载时（`uninstall.sh` 先停看护与屏幕感知，再还原）。还原是尽力而为：节点缺失或权限/只读/内核拒绝而不可写的节点跳过（不逐条输出 Permission denied，只在汇总里列出），写入后读回不同（如被内核温控钳制）单独记为 `warn`，只有真正写入失败才计 `fail`。
- 手动命令：

```sh
sh /data/adb/modules/MW_CpuTurboScheduler/vtools/snapshot.sh status
sh /data/adb/modules/MW_CpuTurboScheduler/vtools/snapshot.sh take --force
sh /data/adb/modules/MW_CpuTurboScheduler/vtools/snapshot.sh restore
```

- 卸载时若还原存在失败项，`$SD/snapshot` 会与旧版 GPU 原值记录一样被保留，便于手动处理；否则随 `$SD` 一起清理。
- WebUI：设置页「附加功能」卡片显示快照是否已生成、保存项数与采集时间；快照仍由 `service.sh` / `uninstall.sh` 自动采集与还原，不提供在守护进程运行中强制重取的入口，避免把已接管的值误存成原始值。

## 功耗与待机开销

### 常驻组件开销（v6.1.43 起）

| 组件 | 默认 | 轮询/唤醒 | 说明 |
|---|---|---|---|
| 调度守护进程 `MW_CpuSpeedController` | 运行 | inotify 事件驱动，无周期轮询 | 仅在档位/配置变化时写 sysfs |
| `screen_aware.sh` | 开启 | 1 秒/次 `getprop debug.tracing.screen_state`；通话检测仅在亮灭屏变化时或通话中每 3 秒查询一次 `dumpsys telephony.registry` | 纯 shell 解析配置，平时仅 1 次属性读取；通话检测按需触发，避免常驻 dumpsys 开销 |
| `telemetry.sh` | 开启 | 60 秒/次，读约 30 个 sysfs 节点 + 追加 1 行 CSV | 开销极小（每分钟 1 次采样） |

### v6.1.43 降耗优化
- 监听脚本增加配置 mtime 缓存：配置文件未变化时不再逐行 fork `tr/sed` 解析，轮询只剩 1 次 `stat`。
- 关闭状态的监听改为 10 秒退避，待机唤醒次数大幅下降。

### 亮屏/性能侧
- S/A 级 uclamp 抬升（均衡 top-app min 20/15、性能前台 max 75/70）会让重负载瞬间功耗略增，属预期取舍。`LaunchBoost` 默认关闭；如需开启（WebUI 调校→全局功能），应用切换瞬间功耗会略增。
- 想进一步压待机功耗：可在 WebUI → 设置 → 附加功能 关闭「数据采样」（不需要采样时）；「屏幕状态感知」建议保留。

## SoC 配置文件索引

每个文件定义 `[meta]`、功能开关、簇到 policy 的映射，以及四档参数。名称表示安装器配置族，并不表示不同 OEM 设备具有完全相同的拓扑或参数。

| 文件 | 配置目标 |
|---|---|
| `conf/MTK720.ini` | 天玑 800U / 720 |
| `conf/MTKG99.ini` | 天玑 G99 |
| `conf/MTK1080.ini` | 天玑 1080 |
| `conf/MTK1100.ini` | 天玑 1100 |
| `conf/MTK1200.ini` | 天玑 1200 |
| `conf/MTK8100.ini` | 天玑 8100 |
| `conf/MTK8200.ini` | 天玑 8200 |
| `conf/MTK8300.ini` | 天玑 8300 |
| `conf/MTK8300Ultra.ini` | 天玑 8300 Ultra |
| `conf/MTK8400Ultra.ini` | 天玑 8400 Ultra |
| `conf/MTK9000.ini` | 天玑 9000 |
| `conf/MTK9200.ini` | 天玑 9200 |
| `conf/MTK9200+.ini` | 天玑 9200 系列配置变体 |
| `conf/MTK9300+.ini` | 天玑 9300 系列配置变体 |
| `conf/MTK9400+.ini` | 天玑 9400+ |
| `conf/SDM660.ini` | 骁龙 660 |
| `conf/SDM750G.ini` | 骁龙 750G |
| `conf/SDM765G.ini` | 骁龙 765G |
| `conf/SDM7G2+.ini` | 骁龙 7+ Gen 2 |
| `conf/SDM7G3.ini` | 骁龙 7 Gen 3 |
| `conf/SDM7G3+.ini` | 骁龙 7+ Gen 3 配置族 |
| `conf/SDM7sG2.ini` | 骁龙 7s Gen 2 |
| `conf/SDM855.ini` | 骁龙 855 / 860 |
| `conf/SDM865.ini` | 骁龙 865 |
| `conf/SDM870.ini` | 骁龙 870 |
| `conf/SDM888.ini` | 骁龙 888 |
| `conf/SDM8G1.ini` | 骁龙 8 Gen 1 |
| `conf/SDM8G1+.ini` | 骁龙 8+ Gen 1 |
| `conf/SDM8G2.ini` | 骁龙 8 Gen 2 |
| `conf/SDM8G3.ini` | 骁龙 8 Gen 3 |
| `conf/SDM8Elite.ini` | 骁龙 8 Elite |

自动匹配范围和运行时校验详见 [SUPPORTED_SOC.md](./SUPPORTED_SOC.md)。

## 仓库文件逐项说明

### 根目录

| 文件 | 用途 |
|---|---|
| `README.md` | GitHub 首页入口（中英文项目简介）。 |
| `README.zh-CN.md` | 本文：中文功能、交互、参数、文件和适配说明。 |
| `module.prop` | root 模块 ID、名称、版本、版本号、作者、简介与 `updateJson`（指向 Release 最新 `update.json` 资产，供 KSU/Magisk 显示「更新」按钮）。 |
| `update.json` | 模块更新清单：`version`、`versionCode`、`zipUrl`、`changelog`、`homepage`；仓库根目录与每个 Release 资产各一份。 |
| `customize.sh` | 安装主流程：SoC 配置匹配、拷贝、I/O/CPUIdle 能力探测、policy 校验和 OPP 校准；升级时恢复旧版遗留的 GPU 原值记录。 |
| `service.sh` | 开机后部署 Scene 入口、采集接管前快照、启动 2 个监听（屏幕感知/数据采样）并看护守护进程；意外退出时先还原原始状态，再回退到 balance 并退避重试；退出时结束各监听并还原快照。 |
| `uninstall.sh` | 停止各监听（屏幕感知/数据采样）及旧版遗留监听、开机服务与守护进程，还原接管前原始 sysfs 快照并清除模块部署文件；仅在发现旧版原值记录时尝试兼容恢复。 |
| `MW_CpuSpeedController` | 预编译 native 调度守护进程；它负责消费配置并处理运行期调度参数。 |
| `SUPPORTED_SOC.md` | 配置族覆盖、policy/OPP 校准与 sysfs 能力检测说明。 |
| `调度说明.md` | 中文 SoC 频点目标、四档逻辑、已知问题和内核边界。 |
| `DEEP_RESEARCH.md` | 深度打磨报告：模块级检查、全 31 SoC 四档参数矩阵、外部资料核查与后续建议。 |
| `CORE_FUNCTIONS.md` | 核心调度功能深度优化：EAS、cpuset、负载均衡、关键线程绑定、I/O 调度器、队列优化、CPUIdle、CFS/EAS 参数（含二进制可调边界与全 SoC 矩阵）。 |
| `SOC_OPTIMIZATION.md` | 全 SoC 参数优化清单（P0 缺陷、P1 mdocs 频率、P2 规范化、P3 比例带归一）及实施状态。 |
| `updateLog.txt` | 版本改动记录。 |
| `LICENSE`（发布包包含） | 上游 GPL-3.0 许可证文本。发布时保留原始许可证和作者声明。 |
| `third_party/MW_CpuTurboScheduler-*-source.tar.gz`（仅仓库保留，不打入发布包） | 固定上游提交的源代码快照，用于提供预编译守护进程来源/对应源代码；源码随公开仓库提供，发布 zip 不再重复打包以减小体积。 |

> **发布包精简**：Release 的 `G_CTS-*.zip` 只包含安装与运行所需文件（`META-INF/`、`module.prop`、`customize.sh`、`service.sh`、`uninstall.sh`、`MW_CpuSpeedController`、`conf/`、`vtools/`、`webroot/`、`LICENSE`）。`README*`、`CORE_FUNCTIONS.md`、`DEEP_RESEARCH.md`、`SOC_OPTIMIZATION.md`、`SUPPORTED_SOC.md`、`调度说明.md`、`updateLog.txt`、`.gitattributes`、`update.json`、`third_party/`、`vtools/ab_sample.sh` 仅保留在仓库中，不随安装包分发。

### `conf/`

31 个 SoC INI 文件逐项列于上一节。每个 profile 的职责相同：定义设备族默认参数；其中 `CoreFramework` 映射逻辑 CPU 簇，四个模式段提供 per-mode 值，安装器再以真机 policy/OPP/sysfs 能力作为最终依据。

### `vtools/`

| 文件 | 用途 |
|---|---|
| `vtools/powercfg.sh` | WebUI/Scene 模式接口；校验档位并更新共享模式状态，不操作 GPU。 |
| `vtools/gen_json.sh` | 从 `module.prop` 生成 Scene 使用的 `powercfg.json`。 |
| `vtools/init_vtools.sh` | 安装时把 Scene JSON 与 `powercfg.sh` 部署到 `/data`，初始化共享模式文件。 |
| `vtools/desc.sh` | 更新 root 管理器展示的设备、档位和守护进程状态。 |
| `vtools/restart.sh` | 通过开机服务请求重启并确认新进程；服务未运行时提供 detached 启动回退（并补取快照、补启各监听服务）。 |
| `vtools/screen_aware.sh` | 屏幕状态感知：息屏自动切 powersave 并记录原档位，亮屏恢复；尊重息屏期间手动切档；通话中保持当前档位、忽略亮灭屏（`skip_in_call`），状态防抖 2 秒（`debounce_sec`）；开关在 `$SD/screen_aware.conf`。 |
| `vtools/telemetry.sh` | 数据采样：`$SD/telemetry.conf`；周期写入 `$SD/telemetry/status.csv`；支持 `sample/status/report`；默认开启。 |
| `vtools/snapshot.sh` | 接管前原始 sysfs 状态快照与还原；支持 `take [--force]` / `restore [--quiet]` / `status`。 |
| `vtools/legacy_gpu_restore.sh` | 旧版 GPU 原值记录恢复（不依赖旧 `/data/powercfg.sh`；供安装器/卸载脚本回退使用）。 |
| `vtools/ab_sample.sh` | 只读采集电量、温度、CPU policy 和可用降频计数；不切模式、不写节点。 |

### `webroot/`

| 文件 | 用途 |
|---|---|
| `webroot/index.html` | WebUI 页面骨架、页面容器和脚本/样式入口。 |
| `webroot/app.js` | 主交互：KernelSU shell bridge、真机探测协议、模式切换、参数编辑、保存/恢复和诊断提示。 |
| `webroot/styles.css` | 响应式 Material 3 主题、模式色、卡片、弹窗、按钮和触屏交互状态。 |
| `webroot/soc-data.js` | UI 使用的 SoC 名称、簇拓扑和 policy 展示回退信息。 |
| `webroot/demo.js` | 浏览器桌面预览的模拟接口和测试数据；不连接真机，不写设备。 |

### `META-INF/`

| 文件 | 用途 |
|---|---|
| `META-INF/com/google/android/update-binary` | recovery 安装入口。 |
| `META-INF/com/google/android/updater-script` | recovery 安装脚本标记。 |

## GPU 功能边界

模块不提供 GPU 频率、Boost、空闲计时器或 GPU/CPU 场景协同控制；模式切换也不会应用 GPU 参数。升级旧版本时，安装器会优先用旧 `/data/powercfg.sh`（若含 `restore_gpu`）、否则用内置 `vtools/legacy_gpu_restore.sh` 恢复旧版保存的 GPU 原值；仍失败时把原值记录改名为 `.orphaned` 保留并继续安装，不再阻塞安装。预编译守护进程中仍包含未启用的旧版 GPU Boost 代码，模块会将其兼容开关固定为关闭；随仓库提供的上游源码快照尚未验证为该二进制的精确构建来源，因此不能声称二进制本身已剔除所有 GPU 代码。

## 许可与鸣谢

- 感谢 **小疣然** 分享和提供 SoC 调度配置参考。
- 感谢 **MoWei** 发布 CpuTurboScheduler 公开模块和相关源码，本项目基于该项目继续修改。
- 本项目保留上游作者信息；上游项目采用 GNU GPL v3。公开发布包含预编译守护进程的版本时，必须随附适用许可证文本和对应源代码/源码可获得方式。源码仓库中的 `third_party/` 快照固定到上游提交（发布 zip 不再重复打包，源码随公开仓库提供），二进制的实际构建来源仍建议由发布者核对。

## 相关文档

- [SoC 映射和能力检测](./SUPPORTED_SOC.md)
- [调度说明与参数研究](./调度说明.md)
- [数据采样与汇总](#数据采样telemetrysh)
- [MoWei 上游项目](https://github.com/MoWei-2077/MW_CpuTurboScheduler)

---

<details>
<summary>English (click to expand)</summary>

## English

G_CTS is an Android CPU scheduling root module derived from [MoWei CpuTurboScheduler](https://github.com/MoWei-2077/MW_CpuTurboScheduler), rewritten and extended by Ghost. It installs through Magisk-compatible module installers and provides a WebUI plus a Scene-compatible mode interface.

> The module does not guarantee longer battery life or higher performance on every device. SoC profiles are starting points, not per-device benchmark claims. OEM kernels, thermal policy, workload, and other system services affect the result. The module does not disable vendor thermal protection or lock CPU minimum frequencies.

## Features

- Four selectable CPU profiles: `powersave`, `balance`, `performance`, and `fast`.
- Detects the device's CPUFreq policies and available operating points (OPPs); install-time calibration snaps profile frequency caps to device-supported values.
- `fast` uses each detected policy's highest readable frequency as its maximum cap and sets the foreground app `uclamp.min` to 100. It does not force the CPU to stay at maximum frequency.
- WebUI displays device, profile, CPU policy, current frequency, configured cap, battery and temperature readings where available.
- WebUI can edit profile parameters, cpusets, I/O settings, CPUIdle governor, and other settings when device capability checks pass.
- Mode changes can be made from the WebUI or the deployed Scene interface at `/data/powercfg.sh`.
- Capability checks are based on the device's live sysfs nodes and permissions. A writable node does not prove that the kernel or driver accepts a requested value.
- The module does not manage GPU clocks, boost, idle timers, or GPU/CPU scene coordination; those remain under system and driver control.
- All 31 SoC profiles disable `LaunchBoost` by default since v6.1.49 (it used to briefly raise the current mode cap by `FreqMulti` = 1.25 on app switches and could race with mode switches); `AffintySetter` (binds system/sensor threads and `kswapd/logd/kcompactd/magiskd/zygiskd/init` to CPU 0-2), `CpuIdleScaling_Governor` (Qualcomm `qcom-cpu-lpm`, MediaTek `menu`, validated by the installer), and `EasScheduler`.
- Governor parameters: `up_rate_limit_us` / `down_rate_limit_us` per mode plus `hispeed_load` (95/90/80/70) and, on `walt` profiles, `pl` (0/1/1/1). All modes keep `*CoreMinFreq = 0`.
- The installer maps `SM7550*`/`crow` to `SDM7G3` and distinguishes `MTK9200` / `MTK9200+` by policy7 max frequency; `MTK8100` / `MTK1100` use a 2-cluster layout (Small p0 + Big p4).
- On upgrade the installer backs up the previous `config.ini` (keeps the latest 3) and archives the previous `service.log` as `service.log.old`; `service.sh` rotates logs (256 KB / 1 MB).
- v6.1.38: per-topology `[Cpuset]` (restricted/system-background = little cluster, foreground 0-6 or 0-7 on 4+4, background 0-2), `IO_Settings.Scheduler = none` with installer preference `none > noop > mq-deadline > kyber > bfq > deadline > cfq`, CPUIdle fallback `configured -> qcom-cpu-lpm -> menu -> teo`, and unified `EasSchedulerValue` (`wakeup 1.5 ms`, `nr_migrate 32`). Details in `CORE_FUNCTIONS.md`.
- v6.1.39: optional `vtools/thermal_guard.sh` watcher (threshold + hysteresis thermal step-down/restore in `$SD/thermal_guard.conf`; disabled by default) with WebUI toggle; `LaunchBoost.BoostRateMs` unified to 1200 ms and `cpuctlUclampBoostMax` to 80.
- v6.1.40: per-tier uclamp/LaunchBoost/hispeed_load (S/A/B tiers), SDM8G2 rate_limit normalized to the standard template, `sparePlan` unified to false, frequency trims for MTK720/SDM750G; new `vtools/battery_aware.sh` (low-battery auto powersave, enabled by default) and `vtools/fps_aware.sh` (FAS-lite jank-triggered top-app uclamp.min boost, disabled by default); WebUI toggles/status for both; installer output reworked into consistent sections with feature-default summary.
- v6.1.48: removed the optional thermal guard, battery-aware auto step-down, and FPS-aware (FAS-lite) watchers (scripts, service hooks, WebUI toggles, telemetry fps/jank columns); retained screen-state awareness (with in-call hold and 2 s debounce) and telemetry. Snapshot restore now silences unwritable-node errors and reports them as skipped instead of failures.
- Screen-state awareness (`vtools/screen_aware.sh`): when the screen turns off and the current mode is not `powersave`, the module records the previous mode and switches to `powersave`; turning the screen back on restores the recorded mode. A manual mode change during screen-off is respected and not overwritten on wake. During a phone call (`skip_in_call=true`, default on; detected via `mCallState=2` in `dumpsys telephony.registry`, with a `dumpsys audio` `MODE_IN_CALL` fallback), screen on/off is ignored and the current mode is held so calls cannot cause repeated mode flips; if screen-off had already switched to `powersave` before the call was detected, the recorded mode is restored once, and the screen state is resynchronized when the call ends. A new screen state must remain stable for `debounce_sec` (default 2 seconds) before switching, filtering transient flicker. Configure `enabled=true/false`, `skip_in_call=true/false`, `debounce_sec=0..10` in `/sdcard/Android/MW_CpuSpeedController/screen_aware.conf` (no reboot needed), or toggle from the **Additional features** card in the WebUI Settings page; the Logs page can switch between the daemon log and the service log (screen awareness / snapshot records).
- Original-state snapshot and restore (`vtools/snapshot.sh`): before the daemon first applies settings on each boot, the service saves the pre-takeover cpufreq / uclamp / cpuset / sched / I/O / CPUIdle values to `$SD/snapshot/sysfs.snap`. The snapshot is restored when the daemon exits unexpectedly, when the boot service exits/is stopped, and on uninstall (`take [--force]`, `restore [--quiet]`, `status` are also available manually). Restoration is best-effort: missing or unwritable nodes are skipped, and read-back differences (for example kernel thermal clamping) are reported as warnings rather than failures.

## Installation

1. Download the release ZIP and install it with a supported root-module manager.
2. Reboot when installation completes so the module service can initialize.
3. Open the WebUI or Scene and select a mode.
4. Review the installation report for detected CPU policies, OPP calibration, and optional feature availability.

The project ZIP is a root-module package, not an ordinary Android application APK. Back up the existing configuration before replacing an installed build. Do not combine it with other tools that write the same CPUFreq, cpuset, or I/O nodes unless you understand how their settings interact.

## WebUI interaction

### Navigation

- **Scheduling**: shows device identity, current mode, mode cards, live policy frequencies, battery and temperature values where readable.
- **Tuning**: has **Mode parameters** and **Global features** tabs.
- **Logs**: displays the daemon log and exposes the available log actions.
- **Settings**: contains appearance, configuration backup/restore, and daemon restart.

### Mode cards

- Selecting a different mode writes the request through `/data/powercfg.sh`, which updates the shared mode state file.
- The UI then polls the daemon and CPUFreq policy limits to report the actual mode and limit-check result. A successful mode-file write does not by itself prove every parameter was applied.
- Tapping the already-selected mode does not request another transition; it only re-renders the selected state.
- The selected card keeps its mode color after touch/hover. The **Undo** action in the result notification requests the previous mode.
- `standby` is not a supported mode.

### Editing and saving

- Numeric fields and frequency sliders are read-only displays. Tap one to choose a value in a dialog; no drag slider is shown.
- The WebUI marks unsaved edits and provides **Save and apply**, **Discard**, and a navigation badge.
- Saving writes `config.ini`, retains the previous configuration as `config.ini.last`, and restarts the daemon so it can reload settings.
- Before saving, the UI validates device-dependent I/O, CPUIdle, and queue-tuning settings against the latest capability report.
- Demo mode is for desktop preview only. It simulates data and does not change a real device.

## Configuration reference

The installed active configuration is `/sdcard/Android/MW_CpuSpeedController/config.ini`. The selected mode is stored separately in `config.txt`. Values in the SoC profiles under `conf/` are defaults; the installer may adjust them for the actual device.

| Section / key | Meaning |
|---|---|
| `[meta]` | Profile name, author, schema version, and daemon log level. Keep `configVersion` compatible with the bundled daemon. |
| `[function]` | Feature switches such as `EasScheduler`, `cpuset`, `LoadBalancing`, `AdjIOScheduler`, `LaunchBoost`, `AffintySetter`, and `CpuIdleScaling_Governor`. |
| `[CoreFramework]` | Maps logical clusters (`Small`, `Medium`, `Big`, `SuperBig`) to kernel CPUFreq policy IDs through `*CorePath`. The installer removes mappings for policies absent on the device. |
| `[powersave]`, `[balance]`, `[performance]`, `[fast]` | Per-mode CPU governor and frequency bounds, uclamp values, governor parameters, and UFS/network options. |
| `*CoreMaxFreq` | Maximum allowed frequency for a mapped policy, in kHz. Profile values are snapped down to a supported OPP when the OPP list is available. `fast` is calibrated to the highest readable frequency. |
| `*CoreMinFreq` | Minimum frequency in kHz. `0` means do not impose a minimum. This module's default profiles leave minimum frequencies unlocked. |
| `UclampTopApp*`, `UclampForeGround*`, `UclampBackGround*` | Per-mode utilization clamp minimum/maximum values, in the configuration's 0–100 scale. `UclampTopApplatency_sensitive` controls the foreground latency-sensitive flag where supported. |
| `ParamSchedPath` and `ParamSched1`–`ParamSched12` | Map numbered values to governor-specific sysfs parameter names. A parameter is meaningful only if the selected governor/kernel exposes that node. Rate-limit values are in microseconds. |
| `[Cpuset]` | CPU lists for `top_app`, `foreground`, `restricted`, `system_background`, and `background`; values use Linux CPU-list notation such as `0-3,6`. |
| `[IO_Settings] Scheduler` | One I/O scheduler choice applied globally to supported block queues. The installer picks a default from the intersection supported by all detected queues. It does not imply a workload-specific performance winner. |
| `[IO_Settings] IO_optimization` | Enables the daemon's queue tuning only when the required queue nodes (`iostats` and `nomerges`) are available and writable on all detected queues. |
| `[CpuIdle] current_governor` | Requested CPUIdle governor. The available list and writable control node are checked on the actual device. |
| `[LaunchBoost]` | App-launch boost duration (`BoostRateMs`), frequency multiplier (`FreqMulti`), and foreground uclamp minimum (`UclampTopAppBoostMin`). |
| `ufsClkGate`, `NetWorkOpt` | Per-mode UFS clock-gating and network optimization flags interpreted by the daemon when supported. |
Do not copy a profile's bus paths or governor parameters to another device without checking its sysfs interfaces. Sysfs availability and permission checks are preconditions, not proof of runtime acceptance. If a value is rejected or left unchanged, trust the reported readback rather than the requested setting.

## Device profiles

`conf/` contains the profile INI files selected by the installer's SoC detection logic:

`MTK720.ini`, `MTKG99.ini`, `MTK1080.ini`, `MTK1100.ini`, `MTK1200.ini`, `MTK8100.ini`, `MTK8200.ini`, `MTK8300.ini`, `MTK8300Ultra.ini`, `MTK8400Ultra.ini`, `MTK9000.ini`, `MTK9200.ini`, `MTK9200+.ini`, `MTK9300+.ini`, `MTK9400+.ini`, `SDM660.ini`, `SDM750G.ini`, `SDM765G.ini`, `SDM7G2+.ini`, `SDM7G3.ini`, `SDM7G3+.ini`, `SDM7sG2.ini`, `SDM855.ini`, `SDM865.ini`, `SDM870.ini`, `SDM888.ini`, `SDM8G1.ini`, `SDM8G1+.ini`, `SDM8G2.ini`, `SDM8G3.ini`, and `SDM8Elite.ini`.

The filename indicates the installer's selected profile, not a guarantee that every phone using that SoC has identical CPU policies, OPPs, sysfs paths, or behavior. See [SUPPORTED_SOC.md](./SUPPORTED_SOC.md) for mapping and device-detection details.

## Repository file guide

### Module root

| File | Purpose |
|---|---|
| `module.prop` | Root-module identity, version, author, and manager-visible summary. |
| `customize.sh` | Installer: selects a SoC profile, copies/calibrates configuration, checks policies and device capabilities, reports results, and prepares module state. |
| `service.sh` | Post-boot service: deploys the Scene interface, saves the pre-takeover snapshot, runs screen-state awareness, and supervises the daemon; on unexpected exit it restores the original state before falling back to balance and retrying with bounded backoff. |
| `uninstall.sh` | Stops screen awareness, the boot service and the daemon, restores the saved pre-takeover sysfs snapshot, and removes module state; it only attempts legacy GPU restoration if an older installation left saved original-value records. |
| `MW_CpuSpeedController` | Prebuilt native scheduler daemon. A pinned upstream source snapshot is included under `third_party/`; the exact build provenance of this binary should still be confirmed. |
| `SUPPORTED_SOC.md` | Profile mapping, calibration behavior, capability-detection rules, and kernel-interface caveats. |
| `调度说明.md` | Chinese technical guide to modes, profile assumptions, and known device/kernel limitations. |
| `updateLog.txt` | Version history and implementation notes. |

### `conf/`

The 31 `*.ini` files listed in **Device profiles** define the defaults for each mapped SoC family. Their shared schema is described in **Configuration reference**. They are templates; installer calibration and runtime device support take precedence.

### `vtools/`

| File | Purpose |
|---|---|
| `powercfg.sh` | Mode interface used by the WebUI and Scene. Validates mode requests and updates the shared mode state without applying GPU settings. |
| `gen_json.sh` | Generates Scene's `powercfg.json` metadata from `module.prop`. |
| `init_vtools.sh` | Deploys the Scene JSON and `powercfg.sh` into `/data` and initializes the shared mode state. |
| `desc.sh` | Updates the root-manager module description with device, active mode, and daemon state. |
| `restart.sh` | Requests a supervised daemon restart and verifies the new process; provides a detached fallback when the service supervisor is unavailable (also takes a snapshot and starts screen awareness). |
| `screen_aware.sh` | Screen-state awareness: switches to `powersave` on screen-off while recording the previous mode, restores it on screen-on, respects manual mode changes made while the screen was off, holds the current mode during phone calls (`skip_in_call`), and debounces screen transitions (`debounce_sec`). Toggle in `$SD/screen_aware.conf`. |
| `snapshot.sh` | Pre-takeover original sysfs snapshot and restore; supports `take [--force]`, `restore [--quiet]`, and `status`; retries writes after a temporary `chmod 0644` when a node rejects direct writes. |
| `legacy_gpu_restore.sh` | Restores legacy GPU `idle_timer` / devfreq min-max records without depending on an old `/data/powercfg.sh`. |
| `ab_sample.sh` | Read-only A/B sampler for battery, temperature, policy, and available throttling counters; it does not change modes or settings. |

### `webroot/`

| File | Purpose |
|---|---|
| `index.html` | WebUI document shell, navigation containers, and local script/style entry points. |
| `app.js` | Main UI state, KernelSU shell bridge, capability parsing, rendering, mode switching, configuration editing, save/restore, and diagnostics. |
| `styles.css` | Responsive Material 3 visual system, mode colors, cards, dialogs, controls, and touch interaction behavior. |
| `soc-data.js` | SoC display names, cluster topology and fallback CPU policy metadata used by the UI. |
| `demo.js` | Desktop-only simulated backend used when no KernelSU bridge is present; never applies settings to a device. |

### `META-INF/`

| File | Purpose |
|---|---|
| `META-INF/com/google/android/update-binary` | Recovery installer entry point. |
| `META-INF/com/google/android/updater-script` | Recovery script marker. |

## GPU scope

GPU clocks, boost behavior, idle timers, and GPU/CPU scene coordination are not controlled by this module. On upgrades from older builds, the installer attempts to restore GPU values recorded by the old module before removing its controls. The prebuilt daemon still contains a dormant legacy GPU Boost implementation; the module forces its compatibility flag off. The included upstream source snapshot has not been verified as the exact source for that binary, so the binary itself has not been rebuilt or proven free of dormant GPU code.

## Diagnostics and A/B testing

Use the module's install report and UI capability messages to understand what the current device exposes. For runtime observations, enable the built-in telemetry sampler (`vtools/telemetry.sh`), which writes `$SD/telemetry/status.csv`; the sampler is observational only and is not a benchmark.

## License and source availability

The upstream project identifies its license as GNU GPL version 3. This repository includes the upstream `LICENSE` and a pinned source snapshot in `third_party/`; the snapshot commit is recorded in its filename. The exact build provenance of the prebuilt daemon should still be confirmed by the release maintainer. Keep original author attribution and notices and ensure that the distributed source corresponds to the binary.

Upstream project: [MoWei-2077/MW_CpuTurboScheduler](https://github.com/MoWei-2077/MW_CpuTurboScheduler).

</details>
