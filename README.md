# OhMyMac 1.5.1

原生 macOS 菜单栏应用，支持 macOS 13 Ventura 及以上的 Apple 芯片与 Intel Mac。SwiftUI、AppKit 和一个用于读取 Mach、libproc 统计的 C 接口，无第三方依赖。

OhMyMac is a native macOS menu bar monitor for Apple Silicon and Intel Macs. View per-core CPU bars, GPU activity, ten hours of memory history and current swap usage. Inspect processes and review cleanup suggestions in English or Chinese.

## 快速开始 / Quick start

在 Mac 上安装包含 Swift 6.2 和 macOS SDK 的 Xcode 命令行工具后执行以下命令。

On macOS 13 or later, use Xcode Command Line Tools with Swift 6.2 and the macOS SDK.

```sh
git clone https://github.com/dennislee666/OhMyMac.git
cd OhMyMac
./build.sh
open OhMyMac.app
```

The build creates a locally signed Universal 2 app. No administrator privileges are needed for monitoring. Click the apple in the menu bar to reopen the dashboard. Cleanup requires selection and confirmation. Per-process GPU percentages depend on driver support.

## 开始使用

首次启动显示监控面板。关闭或最小化窗口后仍记录整机趋势。点击菜单栏中左右各缺一口的苹果，即可重新打开面板。右上角的省略号菜单可以彻底退出。菜单栏位置由 macOS 管理。应用不会自行添加登录项。

- **菜单栏** 平时图标跟随系统明暗。鼠标悬停可查看 CPU、GPU 和内存读数。任一可用指标达到阈值时，苹果图标闪红并在提示中列出高负载资源。默认达到 90% 提醒，触发项降至 85% 以下后恢复。设置里可选择 80%、85%、90% 或 95%，恢复线始终低 5 个百分点。点击「预览 4 秒」可检查效果，不改变采样数据。开启 macOS「减少动态效果」时红色常亮。
- **监控** 默认每 3 秒刷新。三张卡片都显示最近 60 秒的实时走势。下方分别显示 CPU 逻辑核心柱状图、GPU 负载柱状图和过去 10 小时的内存曲线。核心数来自当前设备，核心较多时可横向滚动，把指针移到柱子上查看精确占比。每次采样都保留，约每 30 秒批量写入 `~/Library/Application Support/OhMyMac/history.sqlite3`，正常退出时补写。旧版 history.json 仅作历史输入，保留原文件。首次运行、睡眠或退出期间没有采样的区间留空。仅持久化整机统计。
- **信息** 后台读取机型、CPU、核心、物理内存、GPU、系统构建与内核、内置物理硬盘以及启动数据卷容量。物理硬盘和 APFS 共享空间的统计范围不同。无可靠整机生产日期时显示无法获取。
- **程序** 按名称或 PID 搜索。点击 CPU、GPU、内存列标题切换排序，再次点击反转顺序。程序页每行按整机总资源显示 0–100% 占用条，数字位于条内。CPU 为单核口径除以逻辑核心总数，内存为 RSS 除以物理总量，同时显示实际容量。搜索不会改变分母。进程 GPU 占比为零或没有可信读数时只显示浅灰色 `--`。排序使用未舍入的占比，缺测排在最后。监控页的简版排行仍按列最大值缩放。按进程列出，辅助进程单独计算。选择当前用户的进程后可以请求退出或强制退出，两者均需确认。操作前核对 PID、启动时间、用户，排除自身和 PID 1。图形应用通过 NSRunningApplication 请求退出，其他进程使用 SIGTERM 或 SIGKILL。进程可以拒绝普通退出，强制退出可能导致未保存的工作丢失。
- **设置** 采样间隔 3–10 秒，立即生效并保留。默认跟随系统，中文系统使用中文，其他系统使用英文。也可选择中文或 English，页面底部显示版本号。
- **清理** 点击开始扫描。按大小汇总各来源，每行显示来源、路径、原因和大小，悬停查看处理建议。切换分类会清除选择。放大镜可在访达中定位。逐项勾选后，在确认窗口核对完整路径。文件或目录身份变化、应用仍在运行或权限不足时可能跳过，详情会列出失败项。目录操作包含所有子项，扫描无法保证检测到深层子项的每一次变化。处理前请先退出相关应用。

## 扫描范围和权限

| 分类 | 范围 |
| --- | --- |
| 缓存 | 仅检查用户 Library/Caches 下已退出的 Chrome、Edge、Brave、Chromium 和 Vivaldi 标准配置的 Cache/Cache_Data。只列出可重建网页缓存，至少 100 MiB，含未知文件或符号链接则跳过。首次加载可能变慢或需重新下载 |
| 应用 | /Applications 与 ~/Applications。只列出 Spotlight 记录显示超过 6 个月未用且未运行的程序。只移除应用包，保留个人数据与偏好设置 |
| 大文件 | ~/Downloads 内至少 100 MiB 的普通文件，排除隐藏项和常见下载临时文件 |
| 大附件 | 用户 Library 下 Messages/Attachments、Mail 内的 Attachments、Apple Mail 容器 Mail Downloads，至少 10 MiB 且超过 90 天未修改 |
| 废纸篓 | 主目录 ~/.Trash 的直接子项。可全选再确认永久删除。外接盘独立废纸篓不在范围内 |

扫描仅读取，不默认选择。普通项目由 macOS 移到废纸篓，可在访达中恢复。只有已在废纸篓中的项目可在再次确认后永久删除，禁止与普通项目混选。移动到废纸篓本身不会立即释放磁盘空间。大小为估算值，稀疏文件、共享块和权限均会影响结果。跳过符号链接和顶层 .DS_Store。自定义缓存、受保护目录、第三方聊天软件附件等可能无法发现。缓存可能含离线内容，删除附件可能导致原应用无法再访问。

无需为基础监控授予完全磁盘访问权限。扫描时按系统提示授权下载目录等位置。若需扫描受保护的邮件、信息或废纸篓，可从清理页进入系统设置 → 隐私与安全性 → 完全磁盘访问权限，手动添加并开启 OhMyMac，退出后重新打开再扫描。也可随时在同一位置撤销。此权限范围很广，仅在确有需要时开启。应用不保存密码、不安装 root 服务。受所有权或系统保护限制的项目仍可能无法处理。

## 指标口径

- 整机 CPU 从 Mach 忙碌与空闲计数差计算。逐核负载由系统实际返回的各逻辑处理器计数计算。Intel 的逻辑处理器数可能多于物理核心数。首次采样、休眠或核心数变化后，需要等到下一次采样。采样层进程 CPU 使用两次累计运行时间之差，单核为 100%，多线程进程可能超过 100%。程序页再除以全机逻辑核心数，例如 10 个逻辑核心中的一个满载显示 10%。
- 内存为内部页、固定页和压缩器占用页之和扣除可清除页的估算。进程采用常驻集 RSS，可能包含共享页，不能直接相加对比整机。
- 内存卡片下半部分分为最近 10 小时的物理内存趋势和实时交换区用量。交换区数据来自 `vm.swapusage`，进度条表示已用量占当前已分配容量的比例。macOS 会按需调整容量。未分配时显示「0 MB 未分配」，读取失败时显示「暂无读数」。交换区用量单独展示，不计入物理内存占比或历史。
- GPU 读取 IOAccelerator 的 Device Utilization % 或 GPU Activity(%)，多设备取可读的最大值，显示该设备的驱动名称，名称缺失时回退为默认 Metal 设备。GPU 核心数由驱动报告。只有驱动提供与核数匹配的逐核百分比数组时才使用逐核柱。当前 M4 只能读取设备、渲染和分块利用率，这三项可能重叠，不能相加，也不代表三个核心。驱动不公开的数据留空。监控页简版排行尝试用 TASK_POWER_INFO_V2 的累计 GPU 时间差估算单进程占用率，缺少权限、无有效计数或首个采样时显示横线。M4 实测整机可读，进程计数全部为零，无法提供有效的进程 GPU 排名。程序页不将累计 GPU 时间换算为设备容量占比。完全磁盘访问权限无法保证开放 GPU 数据。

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
