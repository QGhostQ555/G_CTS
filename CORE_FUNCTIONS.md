# 核心调度功能深度优化（v6.1.38-Ghost）

> 范围：EAS 能效调度、核心分组（cpuset）、负载均衡、关键线程绑定、I/O 调度器、队列优化、CPU 空闲调速器、CFS/EAS 参数。  
> 依据：Linux 内核文档（sched-energy / sched-util-clamp / cpuidle）、上游 MW_CpuTurboScheduler 源码快照、LittleYouran_CTS_3 与 uperf 的实机配置、CHIRI 默认值、守护进程二进制字符串与 31 份 `conf/*.ini` 实测核对。  
> 约束：守护进程 `MW_CpuSpeedController` 是预编译二进制，**只有 config schema 里存在的键能被配置控制**；下文区分「已改」「二进制硬编码无法改」「schema 不支持」。

## 0. 二进制实际行为（决定可调边界）

| 功能开关                      | 守护进程写入的节点与值（二进制字符串 + 上游 `Function.hpp` 对照）                                                                                                                                                                                                                                               | 可否由 conf 控制                                 |
| ------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------- |
| `EasScheduler`            | `/proc/sys/kernel/sched_schedstats`(0)、`sched_min_granularity_ns`(conf)、`sched_wakeup_granularity_ns`(conf)、`sched_nr_migrate`(conf)、`sched_migration_cost_ns`(邻近常量 `5000000`，疑似硬编码 5 ms)、`sched_energy_aware`；新内核回退 `/sys/kernel/debug/sched/{wakeup_granularity_ns,migration_cost_ns}` | 仅 4 个 `EasSchedulerValue` 键；其余硬编码           |
| `LoadBalancing`           | `/dev/cpuset/{,*/}sched_load_balance=1`、`sched_relax_domain_level=0`、`memory_migrate=0`                                                                                                                                                                                                  | 仅开关，无参数                                     |
| `cpuset`                  | `/dev/cpuset/{top-app,foreground,background,system-background,restricted}/cpus`                                                                                                                                                                                                          | `[Cpuset]` 五组 cpulist                       |
| `AdjIOScheduler`          | `/sys/block/*/queue/iostats=0`、`/sys/block/*/queue/nomerges=2`、`/sys/block/sda/queue/scheduler`（硬编码 sda）                                                                                                                                                                                 | `[IO_Settings] Scheduler`、`IO_optimization` |
| `CpuIdleScaling_Governor` | `/sys/devices/system/cpu/cpuidle/current_governor`                                                                                                                                                                                                                                       | `[CpuIdle] current_governor`                |
| `AffintySetter`           | 系统/传感器关键线程与 `kswapd/logd/kcompactd/magiskd/zygiskd/init` 绑到 CPU 0-2                                                                                                                                                                                                                      | 仅开关                                         |
| `LaunchBoost`             | 应用切换时各簇上限 ×`FreqMulti` 持续 `BoostRateMs`，前台 `uclamp.min` 抬到 `UclampTopAppBoostMin`                                                                                                                                                                                                        | `[LaunchBoost]` 三项                          |

**二进制里没有、因此本版本无法通过 conf 调的项目**：`sched_latency_ns`、`sched_util_clamp_min/max`、`read_ahead_kb`、`nr_requests`、`rq_affinity`、per-policy 的 CFS/EAS 参数、per-mode 的 I/O 调度器、EEVDF `sched_base_slice`。这些留给后续脚本叠加或 Rust 重写。

## 1. EAS 能效调度

**权威**结论（kernel `sched-energy.rst`）：EAS 只在非对称拓扑（big.LITTLE）上生效，依赖三件事——平台注册 Energy Model（EM）、使用 `schedutil` governor、实现 scale-invariant 利用率（`arch_scale_cpu_capacity` / `arch_scale_freq_capacity`）。任一 CPU 利用率 >80% 时 root domain 标记 overutilized，EAS 关闭并退回负载均衡；非 `schedutil` governor 内核明确不支持 EAS。

**现状核对**

- 31 个配置 `EasScheduler = true`。
- **21 个 `schedutil` 配置**（MTK 全系 15 个 + SDM855/865/870/750G/765G/660）：真正可能走 EAS 的机型。
- **10 个 `walt` 配置**（SDM7G2+/7G3/7G3+/7sG2/888/8Elite/8G1/8G1+/8G2/8G3）：WALT 是高通自己的负载跟踪，配合 `schedutil` 调速器但不依赖 EM；`sched_energy_aware` 在多数高通 WALT 内核不存在，写入失败自动跳过，无害。
- 二进制写 `sched_energy_aware`（推测为 1），安装器**未校验 EM 是否存在**。

**优化与建议**

- conf 层无更多可调项，保持全开。
- 安装期可在真机确认：`cat /proc/sys/kernel/sched_energy_aware`（应为 1）与 `ls /sys/kernel/debug/energy_model/`（有目录说明 EM 已注册，EAS 才真正生效）。
- 若 `schedutil` 机型读回仍为 0 或 EM 目录不存在，说明内核未启用 EAS，属平台限制，不是配置问题。
- 功耗与流畅的取舍交给 uclamp（`cpu.uclamp.max` 压低后台性能点 → 偏置到小核，这是内核文档点名的 Android 用法），本版本 uclamp 四档模板已统一。

## 2. 核心分组（cpuset）

**语义**：cpuset 限定进程组可运行的 CPU 集合，内核调度器只在该集合内选核。Android 分组：`top-app`（当前交互应用）、`foreground`（可见应用/服务）、`background`（后台）、`system-background`（系统后台，SurfaceFlinger/system_server 等常驻此组）、`restricted`（受限应用）。

**对照 LittleYouran_CTS_3（实测向）与 uperf 模板**：

- LittleYouran SDM8Gen2：`ta 0-7 / fg 0-6 / re 0-2 / sb 0-3 / bg 0-2`
- LittleYouran SDM8G3：`ta 0-7 / fg 0-7 / re 0-5 / sb 0-5 / bg 0-1`
- LittleYouran MTK8300：`ta 0-7 / fg 0-6 / re 0-3 / sb 0-3 / bg 0-2`
- uperf 模板（8 核 4+3+1）：`ta 0-7 / fg 0-2,4-7 / bg 0-2 / sb 0-2 / re 0-6`

**原配置问题（26 个配置统一用 `ta0-7/fg0-6/re0-5/sb1-2/bg0-2`）**

1. **`system_background = 1-2`**：系统后台只剩 2 个核且排除了 cpu0，SurfaceFlinger、system_server 等常驻服务全挤在 1-2 上，重载合成时容易与后台抢核掉帧；AOSP/LittleYouran 都给整簇小核。**已改为小核簇**。
2. **`restricted = 0-5`**：在 4+4（MTK8100/1100、SDM660、SDM7sG2）和 4+3+1 机型上把大核/中核放给了受限应用，削弱限制作用；**已改为小核簇**。
3. **`foreground = 0-6`**：在 4+4 双簇机型上排除了 cpu7（大核），大簇 4 核只给 3 个，不对称；**4+4 机型改为 0-7**。
4. **SDM8G3**：`re2-4/sb1-2/bg0-1/fg0-5` 与实测（LittleYouran）偏差大，已改为 `re0-5/sb0-5/bg0-1/fg0-6`。
5. **SDM8G2**：已按 LittleYouran 改为 `re0-2/sb0-3/bg0-2`。

**新规则（按拓扑自动生成，31 个配置已应用）**

| 拓扑                  | 代表配置                                                                                                 | top_app | foreground | restricted | system_background | background |
| ------------------- | ---------------------------------------------------------------------------------------------------- | ------- | ---------- | ---------- | ----------------- | ---------- |
| 4+4（双簇，小核 4 核）      | SDM660、MTK8100、MTK1100、SDM7sG2                                                                       | 0-7     | 0-7        | 0-3        | 0-3               | 0-2        |
| 6+2（小核 6 核）         | MTK720、MTK1080、MTKG99、SDM750G、SDM8Elite                                                              | 0-7     | 0-6        | 0-5        | 0-5               | 0-2        |
| 6+1+1               | SDM765G                                                                                              | 0-7     | 0-6        | 0-5        | 0-5               | 0-2        |
| 4+3+1               | MTK1200/8200/8300/8300U/8400U/9000/9200/9200+/9300+/9400+、SDM7G2+、SDM7G3、SDM855/865/870/888/8G1/8G1+ | 0-7     | 0-6        | 0-3        | 0-3               | 0-2        |
| 3+2+2+1             | SDM8G2                                                                                               | 0-7     | 0-6        | 0-2        | 0-3               | 0-2        |
| 2+3+2+1             | SDM8G3                                                                                               | 0-7     | 0-6        | 0-5        | 0-5               | 0-1        |
| 3+4（SDM7G3+，小核 3 核） | SDM7G3+                                                                                              | 0-7     | 0-6        | 0-2        | 0-2               | 0-2        |

**注意**：cpuset 值受设备实际 CPU 数与 OEM 是否删除分组影响，节点缺失时写入跳过；若 OEM 固件有额外分组（如 `foreground/boost`），本模块不触碰。

## 3. 负载均衡（LoadBalancing）

**二进制行为**：`/dev/cpuset/sched_load_balance=1`（根组与各组）、`sched_relax_domain_level=0`、`memory_migrate=0`。

**解读**

- `sched_load_balance=1`：允许每个 cpuset 组在自己的 CPU 集合内做周期性负载均衡。
- `sched_relax_domain_level=0`：不请求放松调度域边界（-1 为不请求、0 为默认/不放松、1–5 逐级放松）。配合 cpuset 分组，等于「组内均衡、不越组抢核」，是正确的默认取向。
- `memory_migrate=0`：任务跨 NUMA 节点迁移时不强行迁页，手机单节点场景省掉无谓开销。
- 与 EAS 的关系（内核文档）：未过载时 EAS 接管唤醒选核、负载均衡器被禁用；过载（>80%）时 EAS 关闭、负载均衡恢复。因此**分组边界正确比强开均衡更关键**——这也是本轮重写 cpuset 的原因。

**结论**：conf 无参数可调，保持 `LoadBalancing = true`；无 per-SoC 差异项。

## 4. 关键线程绑定（AffintySetter）

**二进制行为**：绑定系统/传感器关键进程线程，并把 `kswapd/logd/kcompactd/magiskd/zygiskd/init` 绑到 CPU 0-2。

**评价**

- 思路与 uperf/LittleYouran 一致：回收、日志、守护进程等系统线程放小核，减少对 UI 线程的干扰并省电；`kswapd`/`kcompactd` 放小核也符合「后台内存回收不该占用大核」的惯例。
- 风险：与厂商 `migt/perfmgr/fas` 的绑核、以及其它绑核模块冲突（可能互相覆盖，或把关键线程钉死导致卡顿/推送延迟）。
- SDM8G3 小核仅 0-1，0-2 会含 1 个中核，无害；SDM8G2 小核 0-2 正好。

**结论**：31 个配置全开；若装了其他绑核/调度模块或出现后台推送异常，在 WebUI「全局功能」关闭该项。无 per-SoC 可调参数。

## 5. I/O 调度器

**现状**：31 个配置 `Scheduler = mq-deadline`；安装器原优先级 `mq-deadline > kyber > bfq > none`。

**依据**

- 现代 Android 设备为 UFS + blk-mq（多队列），设备端有硬件排队；`none` 去掉软件调度与合并开销，随机读写延迟最低。CHIRI 默认 `Scheduler: "none"`；多数现代 UFS 设备出厂即 `none`。
- `mq-deadline` 的价值在公平性/截止时间保证，适合老内核、eMMC 或需要严格公平的场景；与 `nomerges=2`（关闭合并）搭配时收益进一步缩小。
- `bfq` 在手机上开销大，不推荐；`kyber` 适合低延迟但老内核支持少。

**已改**

- `conf/*.ini` 的 `[IO_Settings] Scheduler` 全部改为 `none`。
- `customize.sh` 选择顺序改为 `none > noop > mq-deadline > kyber > bfq > deadline > cfq`：设备共同支持 `none` 就用 `none`，旧内核没有 `none` 时回退 `noop`/`mq-deadline`，再不行按可用项兜底。

**限制**：二进制把 scheduler 路径硬编码为 `/sys/block/sda/queue/scheduler`。若设备块设备不是 `sda`（如 eMMC `mmcblk0`），安装器队列检测能通过但守护进程写 `sda` 会失败；`iostats/nomerges` 用的是通配符 `/sys/block/*/queue/`。真机可 `cat /sys/block/sda/queue/scheduler` 验证是否生效。

## 6. 队列优化（IO_optimization）

**二进制行为**：`/sys/block/*/queue/iostats=0`、`/sys/block/*/queue/nomerges=2`（与 CHIRI 默认一致：`iostats: "0"`、`nomerges: "2"`）。

**解读**

- `iostats=0`：关闭每队列 I/O 统计，省掉热路径计数开销（代价是 `iostat`/部分监控看不到该盘数据）。
- `nomerges=2`：关闭请求合并（0=全开、1=仅简单合并、2=全关）。UFS 高队列深度下合并收益低、CPU 开销高，关闭合理。

**不可调**：`read_ahead_kb`（CHIRI 默认 128）、`nr_requests`（建议 128）、`rq_affinity`（建议 2）——二进制无对应节点字符串。若后续 Rust 重写，建议补上这 3 项并在 `snapshot.sh` 中一并快照。

## 7. CPU 空闲调速器（CPUIdle）

**权威结论（kernel `cpuidle.rst`）**：tickless 系统默认 `menu`（基于最近 8 次空闲时长的均值/方差预测），备选 `TEO`（Timer Events Oriented，以定时器事件分箱统计 hits/intercepts，对定时器密集场景更准）；`ladder` 用于非 tickless。可在 `/sys/devices/system/cpu/cpuidle/current_governor` 运行时切换，受 PM QoS 退出延迟上限约束。

**现状**：16 个骁龙配置 `qcom-cpu-lpm`（高通 LPM 驱动配套 governor，设备树 idle states 深度/延迟信息更准），15 个联发科配置 `menu`。

**已改**：`customize.sh` 由「配置值不可用就直接关开关」改为**候选回退**：`配置值 → qcom-cpu-lpm → menu → teo`，选中第一个 `available_governors` 里存在的值并回写 config；只有全部不可用或节点不可写才关闭开关并提示。这样 MTK 内核若只有 `teo` 也能用，SDM 内核缺 `qcom-cpu-lpm` 时自动退到 `menu`。

**验证**：`cat /sys/devices/system/cpu/cpuidle/available_governors`、`cat /sys/devices/system/cpu/cpuidle/current_governor`。

## 8. CFS / EAS 参数（EasSchedulerValue）

**权威与参考值**

- 内核语义：`sched_min_granularity_ns` 单任务最小运行时间片（默认 3 ms）；`sched_wakeup_granularity_ns` 唤醒抢占阈值（默认 1 ms，越大越不易抢占、延迟越高）；`sched_nr_migrate` 单次负载均衡最大迁移任务数（默认 32）；`sched_schedstats` 调度统计（关闭省热路径开销）；`sched_migration_cost_ns` 迁移成本估计（默认 0.5 ms）。
- LittleYouran_CTS_3 Scheduler 段（多 SoC 实机向）：`min 4 ms / wakeup 1.6 ms / nr_migrate 32 / schedstats off / energy_aware on`；EEVDF（6.6）另用 `base_slice 2.8 ms`。
- **Linux 5.13 起 `/proc/sys/kernel` 下的 CFS 旋钮被移除**，6.6 EEVDF 改用 `sched_base_slice`（debugfs）；新旗舰（8 Elite 等）这些写入会失败跳过，属预期。

**已改（31 个配置统一）**

| 参数                            | 原值                               | 新值            | 理由                                                                                            |
| ----------------------------- | -------------------------------- | ------------- | --------------------------------------------------------------------------------------------- |
| `sched_wakeup_granularity_ns` | walt 1500000 / schedutil 3200000 | 全部 `1500000`  | 3.2 ms 是内核默认 1 ms 的 3 倍多，唤醒抢占过钝，UI 线程被唤醒时难以及时抢占；1.5 ms 与 CHIRI 8550 实测、LittleYouran 1.6 ms 一致 |
| `sched_nr_migrate`            | 30                               | `32`          | 回到内核默认/LittleYouran 值，8 核设备单轮迁移能力足够                                                           |
| `sched_min_granularity_ns`    | 2000000                          | `2000000`（不变） | 比内核默认 3 ms 更细，偏交互延迟；LittleYouran 用 4 ms 偏吞吐，两者都合理，保持偏交互取向                                     |
| `sched_schedstats`            | 0                                | `0`（不变）       | 关闭统计减少热路径开销                                                                                   |

**二进制硬编码、无法配置**：`sched_migration_cost_ns`（字符串邻接 `5000000`，疑似写 5 ms，是内核默认 0.5 ms 的 10 倍，会让任务更粘核）与 `sched_energy_aware`。建议真机 `cat /proc/sys/kernel/sched_migration_cost_ns` 确认：若确为 5000000 且出现「小核满、大核闲」的迁移迟缓，只能等后续版本或 Rust 重写时改为 500000–1000000。


## 9. 全 SoC 变更矩阵（v6.1.38）

| 配置 | 簇拓扑 | cpuset（ta/fg/re/sb/bg） | cpusetCore | wakeup | IO | idle |
|---|---|---|---|---|---|---|
| MTK1080 | S0,B6 | 0-7 / 0-6 / 0-5 / 0-5 / 0-2 | 6-7 | 1500000 | none | menu |
| MTK1100 | S0,B4 | 0-7 / 0-7 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK1200 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK720 | S0,B6 | 0-7 / 0-6 / 0-5 / 0-5 / 0-2 | 6-7 | 1500000 | none | menu |
| MTK8100 | S0,B4 | 0-7 / 0-7 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK8200 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK8300 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK8300Ultra | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK8400Ultra | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK9000 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK9200 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK9200+ | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK9300+ | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTK9400+ | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | menu |
| MTKG99 | S0,B6 | 0-7 / 0-6 / 0-5 / 0-5 / 0-2 | 6-7 | 1500000 | none | menu |
| SDM660 | M0,B4 | 0-7 / 0-7 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM750G | M0,B6 | 0-7 / 0-6 / 0-5 / 0-5 / 0-2 | 6-7 | 1500000 | none | qcom-cpu-lpm |
| SDM765G | S0,M6,B7 | 0-7 / 0-6 / 0-5 / 0-5 / 0-2 | 6-7 | 1500000 | none | qcom-cpu-lpm |
| SDM7G2+ | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM7G3+ | S0,M3,B7 | 0-7 / 0-6 / 0-2 / 0-2 / 0-2 | 3-7 | 1500000 | none | qcom-cpu-lpm |
| SDM7G3 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM7sG2 | S0,M4 | 0-7 / 0-7 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM855 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM865 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM870 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM888 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM8Elite | M0,B6 | 0-7 / 0-6 / 0-5 / 0-5 / 0-2 | 6-7 | 1500000 | none | qcom-cpu-lpm |
| SDM8G1 | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM8G1+ | S0,M4,B7 | 0-7 / 0-6 / 0-3 / 0-3 / 0-2 | 4-7 | 1500000 | none | qcom-cpu-lpm |
| SDM8G2 | S0,M3,B5,S7 | 0-7 / 0-6 / 0-2 / 0-3 / 0-2 | 3-7 | 1500000 | none | qcom-cpu-lpm |
| SDM8G3 | S0,M2,B5,S7 | 0-7 / 0-6 / 0-5 / 0-5 / 0-1 | 2-7 | 1500000 | none | qcom-cpu-lpm |

> `cpusetCore` 原值多为 `4-7`（8G2/8G3/8Elite/SDM765G 与拓扑不匹配：8G2 中核起于 p3、8G3 起于 p2、8Elite 大核起于 p6、765G 中核起于 p6），本轮按「第二簇起点（首个性能簇）→ 7」校准；`CoreAllocation` 语义仍未文档化，`sparePlan` 保持现状（仅 SDM7G3/7G3+ 为 true）。

## 10. 未应用 / 受限项

| 项目 | 原因 | 后续 |
|---|---|---|
| `sched_latency_ns` / `sched_util_clamp_min/max` | 二进制无对应字符串 | Rust 重写时加入；`sched_util_clamp_max` 可做「省电档全局封顶」 |
| `read_ahead_kb` / `nr_requests` / `rq_affinity` | 二进制无对应节点 | 重写时加（建议 128 / 128 / 2） |
| `sched_migration_cost_ns` 硬编码疑似 5 ms | 二进制硬编码 | 真机确认后决定是否用脚本叠加 |
| EEVDF `sched_base_slice` | 6.6 内核用 debugfs 节点，二进制未覆盖 | 新旗舰（8 Elite/8G3 Android 15）后续支持 |
| EAS Energy Model 校验 | 安装器读不到 EM 目录内容 | 可选：安装时检测 `/sys/kernel/debug/energy_model` 并记录 |
| 非 `sda` 块设备 | 二进制硬编码 `/sys/block/sda/queue/scheduler` | 真机确认块设备名；重写时按 `/sys/block/*` 遍历 |
| per-mode 的 I/O / CFS 参数 | schema 为全局单值 | Rust 重写时按档位拆分 |

## 11. 真机验证清单

```sh
# EAS / CFS
cat /proc/sys/kernel/sched_energy_aware
cat /proc/sys/kernel/sched_min_granularity_ns /proc/sys/kernel/sched_wakeup_granularity_ns \
    /proc/sys/kernel/sched_nr_migrate /proc/sys/kernel/sched_schedstats /proc/sys/kernel/sched_migration_cost_ns
ls /sys/kernel/debug/energy_model/ 2>/dev/null | head

# cpuset / 负载均衡
for g in top-app foreground restricted system-background background; do
  echo "$g: $(cat /dev/cpuset/$g/cpus 2>/dev/null) lb=$(cat /dev/cpuset/$g/sched_load_balance 2>/dev/null) relax=$(cat /dev/cpuset/$g/sched_relax_domain_level 2>/dev/null)"
done

# I/O
cat /sys/block/sda/queue/scheduler /sys/block/sda/queue/iostats /sys/block/sda/queue/nomerges 2>/dev/null
ls /sys/block/ | head

# CPUIdle
cat /sys/devices/system/cpu/cpuidle/available_governors /sys/devices/system/cpu/cpuidle/current_governor
```
