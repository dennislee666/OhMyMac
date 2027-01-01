# OhMyMac 1.0

Current release display: **1.0 (Build 11)**; standard bundle short version: `1.0.0`. Historical development versions and Git tags remain unchanged.

原生 macOS 菜单栏应用，支持 macOS 13 Ventura 及以上的 Apple 芯片与 Intel Mac。SwiftUI、AppKit 和一个用于读取 Mach、libproc 统计的 C 接口，无第三方依赖。

OhMyMac is a native macOS menu bar monitor for Apple Silicon and Intel Macs. View per-core CPU bars, GPU activity, ten hours of memory history, current swap usage and disk capacity/real physical I/O. Inspect processes, monitor physical/active virtual network interfaces, and review cleanup suggestions in English or Chinese.


## 产品设计原则 / Product design principles

OhMyMac 面向普通 Mac 用户，不要求了解命令行或系统内部术语。默认显示易懂的名称、真实状态、一个短理由及下一步建议；CPU/GPU、启动机制、路径与技术统计口径作为补充详情，而非主要标题。未知、读取受限及推测应明确标注，零值不能代替缺测。不把占用空间等同于可清理空间，不承诺优化幅度。安全优先：不自动关闭或删除用户工作，只有明确、可核实且用户授权的动作才执行，重要操作提供说明和可撤销方式；中文和英文保持同一含义。

For everyday Mac users: use plain names, a clear status, one concise reason and a useful next step. Keep implementation terms and paths secondary. Label unknown and estimated data; never substitute zero for missing readings. Measured occupation is not guaranteed reclaimable space. Protect active work, require clear authorization for changes, and explain risks and reversibility. English and Chinese must convey the same meaning.

## 快速开始 / Quick start

在 Mac 上安装包含 Swift 6.2 和 macOS SDK 的 Xcode 命令行工具后执行以下命令。

On macOS 13 or later, use Xcode Command Line Tools with Swift 6.2 and the macOS SDK.

```sh
git clone https://github.com/dennislee666/OhMyMac.git
cd OhMyMac
./build.sh
open OhMyMac.app
```

The build creates a locally signed Universal 2 app. No administrator privileges are needed for monitoring. Click the apple in the menu bar to reopen the dashboard. Manual file cleanup requires selection and confirmation; Quick Clean permanently removes only validated rebuildable web caches. Per-process GPU percentages depend on driver support.

## 开始使用

首次启动显示监控面板。关闭或最小化窗口后仍记录整机趋势。点击菜单栏中左右各缺一口的苹果，即可重新打开面板。右上角的省略号菜单可以彻底退出。菜单栏位置由 macOS 管理。应用不会自行添加登录项。

- **菜单栏** 平时图标跟随系统明暗。鼠标悬停可查看 CPU、GPU 和内存读数。任一可用指标达到阈值时，苹果图标闪红并在提示中列出高负载资源。默认达到 90% 提醒，触发项降至 85% 以下后恢复。设置里可选择 80%、85%、90% 或 95%，恢复线始终低 5 个百分点。点击「预览 4 秒」可检查效果，不改变采样数据。开启 macOS「减少动态效果」时红色常亮。
- **监控** 默认每 3 秒刷新。CPU、GPU、内存三张卡片都显示最近 60 秒的实时走势，新增第四张磁盘卡片显示本地容量与独立的最近 60 秒 I/O 读写趋势。下方分别显示 CPU 逻辑核心柱状图、GPU 负载柱状图和过去 10 小时的内存曲线。核心数来自当前设备，核心较多时可横向滚动，把指针移到柱子上查看精确占比。每次采样都保留，约每 30 秒批量写入 `~/Library/Application Support/OhMyMac/history.sqlite3`，正常退出时补写。旧版 history.json 仅作历史输入，保留原文件。首次运行、睡眠或退出期间没有采样的区间留空。仅持久化整机统计。
- **信息** 后台读取机型、CPU、核心、物理内存、GPU、系统构建与内核、内置物理硬盘以及启动数据卷容量。物理硬盘和 APFS 共享空间的统计范围不同。无可靠整机生产日期时显示无法获取。
- **程序** 按名称或 PID 搜索。点击 CPU、GPU、内存列标题切换排序，再次点击反转顺序。程序页每行按整机总资源显示 0–100% 占用条，数字位于条内。CPU 为单核口径除以逻辑核心总数，内存为 RSS 除以物理总量，同时显示实际容量。搜索不会改变分母。进程 GPU 占比为零或没有可信读数时只显示浅灰色 `--`。排序使用未舍入的占比，缺测排在最后。监控页的简版排行仍按列最大值缩放。按进程列出，辅助进程单独计算。只有核实属于当前用户的普通图形应用可手动请求退出或强制退出，两者均需确认并重新核对 PID、启动时间和应用类型。后台及系统进程只读，不发送原始 SIGTERM/SIGKILL。进程可以拒绝普通退出，强制退出可能导致未保存的工作丢失。
- **设置** 采样间隔 3–10 秒，立即生效并保留。默认跟随系统，中文系统使用中文，其他系统使用英文。也可选择中文或 English；配色只有深色（首次默认，保持品牌风格）与原生浅色两档，实时切换并记住选择。页面底部显示版本号。
- **磁盘** 顶部显示本地独立容量池的已用、剩余、总量与占用率，可查看每块物理盘与单独列出的网络卷。点击开始扫描。按大小汇总各来源，每行显示来源、路径、原因和大小，悬停查看处理建议。切换分类会清除选择。放大镜可在访达中定位。逐项勾选后，在确认窗口核对完整路径。文件或目录身份变化、应用仍在运行或权限不足时可能跳过，详情会列出失败项。目录操作包含所有子项，扫描无法保证检测到深层子项的每一次变化。处理前请先退出相关应用。

## 扫描范围和权限

| 分类 | 范围 |
| --- | --- |
| 缓存 | 仅检查用户 Library/Caches 下已退出的 Chrome、Edge、Brave、Chromium 和 Vivaldi 标准配置的 Cache/Cache_Data。只列出可重建网页缓存，至少 100 MiB，含未知文件或符号链接则跳过。首次加载可能变慢或需重新下载 |
| 应用 | /Applications 与 ~/Applications。只列出 Spotlight 记录显示超过 6 个月未用且未运行的程序。只移除应用包，保留个人数据与偏好设置 |
| 旧下载 | ~/Downloads 内至少 100 MiB、超过 90 天且无近期使用记录的普通文件，排除隐藏项和常见下载临时文件 |
| 闲置大文件 | ~/Desktop、~/Documents、~/Movies、~/Music、~/Pictures 内至少 100 MiB、Spotlight 记录超过 90 天未打开且未修改的普通文件 |
| 大附件 | 用户 Library 下 Messages/Attachments、Mail 内的 Attachments、Apple Mail 容器 Mail Downloads，至少 10 MiB 且超过 90 天未修改 |
| 废纸篓 | 主目录 ~/.Trash 的直接子项。可全选再确认永久删除。外接盘独立废纸篓不在范围内 |

扫描仅读取，不默认选择。普通项目由 macOS 移到废纸篓，可在访达中恢复。只有已在废纸篓中的项目可在再次确认后永久删除，禁止与普通项目混选。移动到废纸篓本身不会立即释放磁盘空间。大小为估算值，稀疏文件、共享块和权限均会影响结果。跳过符号链接和顶层 .DS_Store。自定义缓存、受保护目录、第三方聊天软件附件等可能无法发现。缓存可能含离线内容，删除附件可能导致原应用无法再访问。

无需为基础监控授予完全磁盘访问权限。扫描时按系统提示授权下载目录等位置。若需扫描受保护的邮件、信息或废纸篓，可从磁盘页进入系统设置 → 隐私与安全性 → 完全磁盘访问权限，手动添加并开启 OhMyMac，退出后重新打开再扫描。也可随时在同一位置撤销。此权限范围很广，仅在确有需要时开启。应用不保存密码、不安装 root 服务。受所有权或系统保护限制的项目仍可能无法处理。

## 指标口径

- 整机 CPU 从 Mach 忙碌与空闲计数差计算。逐核负载由系统实际返回的各逻辑处理器计数计算。Intel 的逻辑处理器数可能多于物理核心数。首次采样、休眠或核心数变化后，需要等到下一次采样。采样层进程 CPU 使用两次累计运行时间之差，单核为 100%，多线程进程可能超过 100%。程序页再除以全机逻辑核心数，例如 10 个逻辑核心中的一个满载显示 10%。
- 内存为内部页、固定页和压缩器占用页之和扣除可清除页的估算。进程采用常驻集 RSS，可能包含共享页，不能直接相加对比整机。
- 内存卡片下半部分分为最近 10 小时的物理内存趋势和实时交换区用量。交换区数据来自 `vm.swapusage`，进度条表示已用量占当前已分配容量的比例。macOS 会按需调整容量。未分配时显示「0 MB 未分配」，读取失败时显示「暂无读数」。交换区用量单独展示，不计入物理内存占比或历史。
- GPU 读取 IOAccelerator 的 Device Utilization % 或 GPU Activity(%)，多设备取可读的最大值，显示该设备的驱动名称，名称缺失时回退为默认 Metal 设备。GPU 核心数由驱动报告。只有驱动提供与核数匹配的逐核百分比数组时才使用逐核柱。当前 M4 只能读取设备、渲染和分块利用率，这三项可能重叠，不能相加，也不代表三个核心。驱动不公开的数据留空。逐进程 GPU 百分比没有跨驱动可验证的容量单位，两个排行均明确显示缺测横线，不再查询未核实的进程 GPU 计时值。M4 实测整机 GPU 可读。完全磁盘访问权限无法保证开放 GPU 数据。

## 构建和验证

在目录中使用带 macOS SDK 和 Swift 6.2 的 Xcode 命令行工具执行以下命令。

```sh
./build.sh
./test.sh
./test-menu.sh  # 在图形会话下运行独立的菜单栏测试窗口
./test.sh x86_64  # Apple 芯片上需要已安装 Rosetta 2
lipo -archs OhMyMac.app/Contents/MacOS/OhMyMac
otool -arch all -l OhMyMac.app/Contents/MacOS/OhMyMac | grep -E 'architecture|minos'
codesign --verify --strict --verbose OhMyMac.app
```

构建脚本合并 arm64 和 x86_64，生成图标并进行本地 ad hoc 签名。未使用 Developer ID 签名或公证，跨设备下载可能遇到 Gatekeeper 限制。重编译后系统可能要求重新授权。

验证环境为 Apple M4、macOS 15.7.3。两种架构分别通过原生和 Rosetta 2 运行测试。测试用独立临时目录检查历史淘汰与恢复、扫描阈值、应用和缓存发现、符号链接、文件变更、未选择保护和废纸篓范围，并读取实时系统统计。Tests/Render.swift 是独立的界面检查入口。执行 `./render.sh` 编译后，可执行 `.build/render live` 、`.build/render tasks` 或 `.build/render info` 在 Screenshots 目录生成真实截图。fixture、missing、cleanup 模式使用隔离的测试数据。详见 [审计报告](AUDIT.md)。未在 Intel 真机或 macOS 13 真机验证，未实测终止其他程序、移除用户文件或永久清空实际废纸篓。

## 许可证 / License

本项目采用 [MIT 许可证](LICENSE)。请在分发时保留版权及许可声明。

Licensed under the [MIT License](LICENSE).


## 1.6.0 资源优化与磁盘 / Optimize and Disk

- **一键资源优化 / One-click Optimize:** 默认不选。只推荐在本次 OhMyMac 运行期间连续至少 30 分钟隐藏、未激活、无子进程、无磁盘读写增长、CPU ≤ 单核 0.5%、整机 GPU ≤ 3% 的明确支持的普通 GUI 应用；任何缺测、睡眠、活动、进程身份变更均中断证据。有些闲置应用因数据不足不会推荐。终端、开发、远程访问、浏览器等不在自动退出建议范围。用户核对选择并确认，然后重新验证，以正常退出请求处理，绝不强制退出。应用可能提示保存内容。显示真实 CPU/GPU/内存/Swap 前后读数，内存缓存和 Swap 由 macOS 管理，不强制清除。
- **磁盘 / Disk:** 从 diskutil 的物理磁盘与 APFS 容量池核对所属关系，APFS 多卷共享容量只计一次；不将网络卷、磁盘镜像重复计入本地总量。无法核实独立容量或按物理盘分配共享池时显示不可用。网络 SMB/NFS/AFP/WebDAV 使用系统缓存挂载容量，独立列出，不报告远端物理 I/O。IOKit IOBlockStorageDriver 的真实累计读写字节差分为十进制 MB/s；首帧、缺测、计数重置、驱动变更、长采样间隔不填零。监控卡可切换各本地磁盘，磁盘页可展开各盘明细。物理 I/O 包含系统所有访问，容量池可能不同于设备标称容量。
- **一键清理 / One-click Cleanup:** 一次点击扫描支持的本地目录，自动只永久删除严格识别、已关闭浏览器的可重建 HTTP 缓存（同目录原子隔离后重新验证），任何未知文件布局、链接、运行中浏览器跳过；不会清空废纸篓，不碰个人文件、登录态、设置。显示处理结果和启动数据卷实际可用空间前后读数；其他系统活动会影响读数，手动移入废纸篓不等于已释放磁盘。
- **手选建议 / Manual review:** Downloads ≥100 MiB，超过 90 天且无近期打开/修改记录（优先 Spotlight 最后使用、加入时间；缺失时标明创建/修改时间，不能称未使用）；桌面、文稿、影片、音乐、图片目录普通大文件 ≥100 MiB，须有超过90天的 Spotlight 最后打开记录且无近期修改；已退出应用须有超过6个月的 Spotlight 最后使用记录。明确显示原因；默认不选，确认后移入废纸篓，清空需另行明确选择并独立确认。
- Metadata or kernel readings that cannot be verified are treated as unknown, never zero or unused. The optimization recommendations are not persistent and are not a guarantee of reclaimable memory; review open documents before confirming.


## 网络 / Network

- 每个实际以太网、Wi-Fi 网卡与活动虚拟网卡/隧道显示系统设备名、类型、IPv4/IPv6、下载/上传速率以及最近 60 秒走势。物理类型由 SystemConfiguration 识别，不假设 en0 的类型。局域网地址与隧道地址独立展示，隧道不一定代表 VPN。环回及无地址/近期流量的虚拟接口不列出。
- 从系统 64 位接口累计字节计算 Rx/Tx 十进制 MB/s；总量只合计活动物理网卡，避免通过隧道/桥接重复计数。驱动提供的连接速率与瞬时吞吐分别显示；无法读取时显示缺测。断线、重出现、计数重置、时间间隔过长不填零。
- 应用启动即在后台进行有限的 HTTPS 公网出口查询，并分别展示面向国内、海外目标的探测结果（参考 [Sukka 多出口查询](https://ip.skk.moe/multi) 的思路，而非遍历数百个探针）。国内目标使用 IP.cn、IPIP.net，海外目标使用 Cloudflare 和 IPinfo。成功结果每 15 分钟更新，网络路径变化防抖重测，失败按退避间隔重试。每个 HTTPS 请求均限定时间和响应大小；服务会看到请求源地址；不传本地地址、网卡信息、用户文件，不记录 IP、不修改系统路由，也不绕过现有 VPN 或代理。结果仅代表该请求访问该目标时观察到的出口，并不意味着所有国内或海外流量都使用该地址；失败或不同结果会单独显示，并标注时间。自动查询独立于网络页可见性，不影响应用启动和本地监控。合成回归不实际访问公网查询服务。
- Automatically checks public egress at launch in the background using a bounded set of mainland-target and overseas-target HTTPS probes. Mainland-target probes: IP.cn and IPIP.net; overseas-target probes: Cloudflare and IPinfo. Successful results refresh every 15 minutes, network path changes are debounced, and failed probes retry with backoff. Providers see source IPs; no local addresses, interface details, files or telemetry are sent. Existing proxy/VPN routing is preserved. Results are observations per target, not a determination of all traffic routes; unavailable and stale results are labeled.


## 1.7.0 磁盘空间分析 / Disk space analysis

磁盘页新增“空间分析”：用户主动点击扫描，不自动分析其他磁盘、不读取文件内容，以及不删除任何数据。按应用程序、个人文件、下载、缓存与日志、应用数据、开发环境、iOS 备份、废纸篓、系统及其他展示实际分配的文件块。支持类别、最大目录和下一层目录占用，目录父子不能相加。使用无符号链接的文件描述符逐级遍历本地启动数据卷，防止跨挂载、重复硬链接和路径替换。空间只表示扫描时可访问文件的分配块（不同于逻辑大小）；跨 APFS 克隆的共享块、快照、可清除空间和保护目录不可精确核算。系统报告的容量与扫描合计并列展示，差异只是未能解释的数值，不是垃圾容量。支持实时进度、取消和部分结果，不在后台反复扫描。

The Disk tab now offers an explicit, read-only analysis. It reads allocated filesystem blocks for visible files (not file contents), deduplicates hard links, does not follow symbolic links or cross mount boundaries, and keeps network/other devices out of scope. Categories and bounded directory drill-down show where files reside. APFS shared blocks, snapshots, purgeable space and unreadable paths cannot be reconciled precisely; the difference is not guaranteed reclaimable space.


## 启动项 / Startup

新增“启动”页帮助普通用户了解浏览到的开机、登录或后台触发项目。应用名、厂商、用途、启动时机、目前是否运行和关闭影响分别展示；不确定的厂商或用途明确标为推测或未知。技术细节可展开查看。读取用户级、全局及系统 LaunchAgent/LaunchDaemon 的公开 plist 和 launchctl 状态，区分登录、开机加载、定时、事件触发与仅注册；仅注册不一定自动启动。默认只展示第三方有明确启动条件的项目，系统、按需和来源未知的记录从“全部记录”打开。系统的“登录项与扩展”中的现代后台/登录注册没有可靠的完整第三方公开读写接口，应用内提供系统设置入口，不伪造这些状态。

仅能确认签名、准确配置、当前用户位置及登记路径并明确非关键的第三方用户级更新程序才能在 OhMyMac 内逐项启用/关闭（当前保守支持经过验证的 Google 更新器）。切换前用户确认，重新核对身份；用 launchctl 启用/禁用并验证结果，不终止运行中的进程、不删除 plist、不修改系统或其他用户项目。更改更新器可能推迟软件更新，用户可再启用。NAS 挂载、远程控制、网络、开发、维护、系统及不明职责的项目只能查看。其他登录或后台项目使用系统设置管理。没有可靠权限或状态时显示未知。

Startup shows observable login, boot-loading and background/event-driven mechanisms with clear names, vendor/purpose evidence, separate enablement and runtime, and a concise explanation of possible consequences. Modern Login Items & Extensions are managed through the official System Settings entry; macOS does not expose a reliable complete third-party read/write API. Only precisely verified noncritical current-user third-party updaters (currently the supported Google updater) receive an in-app reversible toggle, with confirmation and verification. No bootout, process termination, plist deletion, privileged control or bulk actions.


## 一键诊断、设备健康与自身开销 / Diagnosis, device health and footprint

监控页点击“一键诊断”获取 CPU/GPU 当前与最近有效样本、原生内存压力、磁盘剩余空间和读写数据，并给出通俗检查建议；交换空间本身不等于故障，磁盘读写不等于饱和，当前进程排行不表示持续高负载。无已知网络证据时不发外部请求、不推断互联网慢。信息页“设备健康”读取系统电池数据、热压力、睡眠阻止和当前活动线索；缺少公开的可信温度或风扇读数时显示不可用。CPU 不是瓦特/真实耗电量。诊断和健康都是只读、按需读取、不执行修复。

监控窗口隐藏时保持必要的菜单栏与闲置证据采样，停止可视化使用的逐核/全进程/磁盘采样和不必要的界面更新，网络页隐藏后停止网络采样；空间分析和启动项只按需扫描。通过 `./test-footprint.sh` 独立测量可见/隐藏模型采样的进程 CPU 与 RSS（不含 GUI 绘制及子命令），不夸大为整机能耗。产品计划与验收见 [ROADMAP.md](ROADMAP.md)。

Diagnosis uses actual recent CPU/GPU measurements, native memory pressure, disk free space and observed disk I/O to recommend next steps. Device Health uses supported battery/thermal/sleep information, labels missing temperature or fan readings as unavailable, and never equates current CPU load with actual power. Both are on-demand and read-only. The separate footprint harness measures model-process CPU and lifetime peak RSS with the dashboard visible or hidden, not complete GUI/child-process energy use.


## 配色 / Appearance

设置中提供两种手动配色：首次默认深色，与系统主题无关；浅色采用 macOS 原生窗口、控件、文字和分隔线语义色，并针对浅色背景调整图表对比度。切换立即应用且跨启动保存，无跟随系统选项；系统菜单栏图标仍遵循实际菜单栏可读性。

Settings offers exactly two manual themes. Dark is the brand/default appearance even on a light system. Light uses native macOS window and control surfaces, semantic labels/separators and readable chart accents. The choice applies immediately and persists across launches.


## 1.0 操作入口 / Simplified entry points

顶部标签依次为监控、程序、磁盘、网络、启动、信息、设置。页面主操作统一在原导航栏右侧，不重复设置第二行；程序和设置无全局主操作时右侧留空。采样间隔仍在设置内调整，退出可通过标准 ⌘Q 或菜单栏图标右键选择。监控的 CPU、GPU、内存、磁盘共用圆环、标题、背景、网格图表和尺寸层级；磁盘仍显示真实容量、读写 MB/s、范围选择和缺测。监控页“一键优化”打开资源优化窗口并开始安全评估，所有应用及缓存仍由用户明确选择和确认，当前活动应用不会自动退出。磁盘页并列“一键清理”和“磁盘分析”。一键清理统一执行扫描与严格验证的已关闭浏览器可重建缓存清除，其他建议项默认不选，移到废纸篓和永久删除仍分别确认；停止操作时显示部分结果。磁盘分析只读，直接进入归因并开始扫描，保留目录下钻，不删除任何数据。

All seven tabs share one header row, with page-level actions aligned at the right of the existing navigation. No second action row or sample/quit controls in the header. Sampling remains in Settings; quit via Command-Q or the menu bar icon’s context menu. Navigation: Monitor, Processes, Disk, Network, Startup, Info, Settings. The four monitor cards share the same metric ring, typography, card framing and trend design; disk retains capacity, scope and verified I/O measurements. Monitor opens One-click Optimize in a detail sheet and begins assessment; it never quits unconfirmed apps. Disk offers two parallel actions: One-click Cleanup scans supported local categories, clears only strictly verified rebuildable web caches of closed browsers, and leaves the other suggestions unchecked for explicit review. Disk Analysis starts the read-only attribution view. Settings is the final tab.
