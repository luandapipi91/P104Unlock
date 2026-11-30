实际宽度突破 x4（达到 x8 或 x16）并通过 Gen2 / CUDA 验证即算解锁成功，自动丢弃本轮收集信息，不生成收集 ZIP；失败、仍为 x4、清理告警或只读采集仍保留。原生恢复记录及原始寄存器备份不删除。

2026-11-07：v4.5 补齐自动入口和解锁准入：
P102-100（1B07）、P104-100（1B87）、P104-101（1BC7）、P106-100（1C07）、P106-090（1C09）。
旧 v4.4-p102 漏掉 1C07 的自动选卡，因此单张 P106-100 也会报 Selection failed。
现在这五种设备均可由 Auto-Unlock.cmd 自动选卡；多张矿卡需通过 -Bdf 指定目标。
新增 P104-101 / P106-100 沿用标准宽度协商及独立 Gen2，并开放受保护的
8086:0C01 / 8086:1901 主机 PEG 通道组路径；8086:1601 仍仅开放已收集的 P104-100。
新增型号要求 VBIOS 可读取并记录版本，尚无版本指纹和实机成功验证；实际速度、宽度及 CUDA 校验决定结果。
P104/P106-090 专用 ROM 请求2、位29和分拆 PEG 实验仍保持原有限制。
型号 ID 参考 NVIDIA 官方列表：https://download.nvidia.com/XFree86/Linux-x86_64/595.84/README/supportedchips.html

2026-11-05：v4.4 新增 P102-100（PCI\VEN_10DE&DEV_1B07）自动选卡及 AutoPEG 支持。
P102 的私有 PEG 通道组路径适用于 Intel 8086:0C01 / 8086:1901；8086:1601 仍仅支持 P104。
P102 读取并记录 VBIOS 版本，暂不限制版本指纹；保留芯片身份、平台布局、通道组签名、
事务恢复、双端实际链路及 CUDA 校验。尚未经 P102 实机验证，不保证达到 Gen2 x16。
P104/P106 专用 VBIOS 请求2和位29实验不向 P102 开放。完整解压后运行 `Auto-Unlock.cmd`。

## 当前版本：AutoPEG v4.5 P 系列支持（2026-11-07 更新）

用户确认 B150M-A D3 / Intel 8086:1901 / P104 的此前故障受到另一个解锁程序
干扰；卸载后，直接使用原 v4.4（保留 SBR）也能成功。该平台继续使用完整 v4.4
包中的 `Auto-Unlock.cmd`，不需要 4.4.1–4.4.4 实验包或额外 no-sbr 参数。

主线已恢复至 v4.4 行为，撤回此次故障调查新增的 HAL/ECAM 回退、PCI 诊断入口、
B150 默认仅 Gen2 保护及 B150 no-sbr 特例；保留 v4.4 的 LNKCTL2 HASD 修正。
原有平台匹配和硬件校验继续生效，单台成功不代表所有主板均支持。
该结论来自用户实测反馈，本次回退不包含新的远程硬件测试；详细总结见
`research/notes/B150M-A-D3-HAL-SHORT-READ-20261105.zh.md`（源码仓库根目录下）。

## Gen2 解锁后显存频率异常修正（2026-11-02）

根据用户提供的两次独立复现及多轮稳定性反馈，旧版在变速后将 GPU LNKCTL2 的受控位设置为 `0x22`（Gen2 + Hardware Autonomous Speed Disable）。本版改为 `0x02`，清除 bit5，允许驱动自主变速并恢复显存性能状态。使用 PCIe capability + 0x30 定位寄存器（常见偏移 0xA8），以 16 位读改写保留其他位，并读回检查。

完整解锁和仅完成 Gen2 两条路径均会修正已经处于 Gen2 的旧设置；驱动重启后再次执行修正。Python 参考实现同步调整。原始配置仍按原恢复机制保留。此改动已加入离线回归，显存频率恢复、负载带宽及长期链路稳定性仍需实卡确认；反馈中的 Gen2 x16 结果不能替代其他平台验证。

# PSeriesUnlock Native：原生 C++ x64

正式自动解锁 V4.5：完整解压后运行 `Auto-Unlock.cmd`。现已纳入用户确认成功的
ASUS H97-PLUS / E3-1285 v4 / P104（CPU PEG 8086:1601）配置，无需单独的H97试验包。
自动匹配范围与运行说明见 `AUTO-PEG.zh.md`。一键脚本需要系统PowerShell；下文所列
不依赖PowerShell等组件是指原生EXE本身。

使用 MSVC C++17 编译，`/MT` 静态链接运行库。运行电脑不需要 .NET、VC++ 可再发行运行库、
Python、PowerShell、WMI/CIM、CUDA Toolkit 或 nvidia-smi。
设备/资源查询使用 SetupAPI/CfgMgr32，NVIDIA 查询和数据验证直接使用已安装显卡驱动提供的
`nvml.dll`、`nvcuda.dll`。需要 Windows 10/11 x64 和工作正常的 NVIDIA 驱动。

## 使用

P106 ROM请求2实验现已按本卡GP106.rom开放：10DE:1C09、VBIOS86.06.5B.00.0A可显式使用
`--experimental-vbios-width`，不能同时加位29选项。详见 `P106-ROM-REQUEST2.zh.md`。
它只移植请求2及尾部处理，并非完整ROM初始化，实机扩宽效果未验证。

新增显式P106-090实验 `--experimental-width-bit29`，仅限10DE:1C09及VBIOS86.06.5B.00.0A，默认关闭。
训练期间临时清88150位29并在启用前恢复；失败保持真实结果，恢复不完整保持停用。
详见 `EXPERIMENT-P106-BIT29.zh.md`。这不是已验证的x16修复，不适用于P104。

宽度研究采样：`--diagnose`新增临时MEM窗口内写宽度前/后的快照，输出XP、内部WIDTH、XV0、
WINIDLE、CYA1和LINK_RATE；默认控制写入不变。该研究版尚未新增88150位29写入，不能当作x16修复版。

Gen2 重载后回落修正：如果激活时双端已经达到Gen2、随后NVIDIA驱动重载又将稳定目标宽度的
链路降回Gen1，则在重载后新建CUDA预热上下文，重新应用原Gen2设置一次。
不再次PnP/SBR，不常驻20ms回写；失败仍恢复策略并报告，最终仍要求双端Gen2和独立CUDA验证。
日志标记为 `post-reload-gen2-reactivate-once`。这一路径待实机验证。

解压完整包，保留 `drivers\SvIoCtrlx64.sys`。
新增 x8 测试与替代驱动的包请完整保留 `drivers` 目录，见 `BACKENDS.zh.md`。

```powershell
# 普通终端，只读枚举设备及 Windows 分配资源，不加载驱动
.\PSeriesUnlock.exe list --resources
.\PSeriesUnlock.exe self-test
.\PSeriesUnlock.exe driver-diagnose

# 管理员终端，把 BDF 换成实际目标
.\PSeriesUnlock.exe status --bdf 0000:01:00.0 --load-driver
.\PSeriesUnlock.exe status --bdf 0000:01:00.0 --load-driver --research
.\PSeriesUnlock.exe unlock --bdf 0000:01:00.0 --load-driver

# 针对当前 x4 日志，推荐使用此命令采集差异定位信息
.\PSeriesUnlock.exe unlock --bdf 0000:01:00.0 --load-driver --diagnose

# 有占用或NVML无法确认空闲时，显式允许继续（可能中断桌面/图形/CUDA工作）
.\PSeriesUnlock.exe unlock --bdf 0000:01:00.0 --load-driver --allow-busy --diagnose

# 清理本版在本次启动中断的事务
.\PSeriesUnlock.exe recover --bdf 0000:01:00.0 --load-driver
```

`--allow-busy` 仅用于 `unlock` / `widen`，默认关闭。它允许活动显示、GPU利用率非零、
计算/图形进程占用，以及占用查询不支持或缺少导出时继续；开始准备、PnP禁用和重启前都会使用同一选项。
程序打印具体查询名、返回码及数量，不终止任何进程。复位可能使正在运行的图形/CUDA程序失败、
桌面黑屏或丢失未保存工作；这不是保证“带负载无中断”解锁。
NVML初始化/目标选择、GPU丢失、Code0/Code22、设备身份、资源白名单、清理和最终CUDA验证仍必须通过。
可与 `--target-width 8`、任一 `--backend` 或显式 VBIOS 实验组合；该选项不会写入恢复记录供后续默认继承。
新的失败日志能区分实际占用与查询不可用；原来的合并错误不能单凭文字确认是哪一种。

`--diagnose` 只增加 Detect 后、启用后、等待超时处的双端配置读取；
不增加 SBR、Link Disable、重训或寄存器写入。未指定时不增加这些过程采样。
详见 `PYTHON-PARITY.zh.md` 对用户日志的逐步分析。

新增 `status --research`：只读采集实际驱动/VBIOS版本、双端配置、XP/内部活动宽度、
XV0/WINIDLE及相关准备字段，不修改GPU、策略或设备状态。
研究结果见 `P104-X16-RESEARCH.zh.md`。实际卡的 VBIOS 已确认包含请求2和后续控制位处理；
这些动作尚未加入默认解锁，不能将研究包当作已经验证的x16修复版。

现已提供显式实验开关。先运行：

```powershell
.\PSeriesUnlock.exe widen --bdf 0000:01:00.0 --load-driver --experimental-vbios-width --diagnose
```

本命令实际增加本卡 VBIOS 请求2和C800/4800收尾，只验证扩宽，暂不激活Gen2。
详细步骤、限制及新版恢复说明见 `EXPERIMENT-VBIOS-WIDTH.zh.md`。

支持：P102-100（1B07）、P104-100（1B87）、P104-101（1BC7）、P106-100（1C07）、P106-090（1C09）。
明确选择 BDF、验证独占上游、Windows 资源分配、MCFG/ECAM、PCI/芯片身份、设备健康和空闲。
驱动必须匹配固定 SHA256；临时服务使用本次运行的独立名称，正常退出停止并删除。
程序不修改驱动签名策略、内存完整性或驱动阻止规则。加载失败直接报告系统错误。
如果同名 Seavo 设备已加载，程序拒绝接管未知已加载镜像。

Win10 22H2 / 19045 可以运行本程序。`StartService Win32=577` 表示系统无法验证驱动数字签名，
不是降低 EXE 编译目标或安装 .NET 可以解决的问题。在加载失败的电脑上运行：

```cmd
PSeriesUnlock.exe driver-diagnose > driver-diagnose.txt 2>&1
```

此命令不加载驱动、不读写显卡、不改服务或安全配置；采集系统版本/补丁号、驱动哈希、
离线缓存 Authenticode 结果及最近256条 CodeIntegrity 记录中与该驱动有关的事件和关联签名事件。
建议在失败后立即运行；如日志不可访问，可使用管理员终端。普通签名检查通过不代表内核策略接受。

`unlock` 默认目标为 **Gen2 x16**，`widen` 默认验证 **实际 x16**。
显式传入 `--target-width 8` 可测试 Gen2 x8 / 实际 x8；默认流程不变。
上游报告最大 x8 时，程序仍拒绝 x16 目标，但允许显式 x8 请求；实际仍 x4 会失败。
已处于 Gen2 x4 的电脑不会因此变成“速度解锁失败”。本轮详细分析见 `LATEST-FINDINGS.zh.md`。

```cmd
PSeriesUnlock.exe unlock --bdf 0000:10:00.0 --load-driver --target-width 8 --diagnose
PSeriesUnlock.exe status --bdf 0000:10:00.0 --load-driver --backend bsrcio --research
PSeriesUnlock.exe unlock --bdf 0000:10:00.0 --load-driver --backend bsrcio --target-width 8 --diagnose
```

替代后端显式选择 `--backend bsrcio` 或 `--backend mydrivers`；默认 `seavo`。
每次只加载指定驱动，加载失败即退出，不自动连续更换驱动或修改签名策略。
BS_RCIO 只支持低于4GiB的物理地址；BAR/ECAM超出时明确拒绝，不能截断地址。
新版恢复格式v4保留实际目标宽度和位29实验恢复状态，能读取旧v1/v2/v3记录；恢复命令也可带同一后端参数。

## 与原版流程的关系

依据 `P系列_Gen2x16_20261030\pseries_gen2.py` 及同目录 README，
保持“在线 x16 → 禁用/Code22 → SBR100ms → 原 BAR0/MEM → 再写 x16 → 关闭 MEM →
LD/Detect100ms → 清理 → 启用/Code0 → 扩宽检查 → CUDA 预热/Gen2 → 必要重载 → 独立校验”。

正常清理没有旧 C# 版多出的桥控制/Command 重复写入；异常 `finally` 也按照原版顺序，
依次尝试 reset、link、command、pm、bar，尝试所有清理项，清理不完整时保持停用并留下记录。
不把手动 `recover` 流程插入正常解锁路径。
所有 Gen2 策略掩码、速度请求、能力检查和成功条件保留。

## 恢复记录

默认：`C:\ProgramData\PSeriesUnlockNative\256.state`（256 是 01:00.0 的 BDF 十进制编码）。
可用 `--state <路径>` 指定；临时资源写入前保存 undo，原子替换并刷新到磁盘，含 SHA256 损坏检查。
记录绑定启动 GUID、设备实例、PCI/SubSystem、上游及窗口，失配时不回放。
`recover` 恢复临时 BAR/PM/Command、设备启用状态和临时注册表策略，不等于完全还原已解锁链路。

**原生 `.state` 与旧 C# `.json` 不是同一种格式，不要互相覆盖或改扩展名。**
本版原生记录为v4，兼容读取旧原生v1/v2/v3；新实验pending状态须使用本版恢复。
如果旧版留下未恢复的临时事务，先用旧版完成恢复；本次用户日志已显示临时资源清理和策略恢复完成。
强制结束进程时可能留下本次 `PSeriesNative_<PID>_<随机值>` 服务；只清理经确认属于本工具的服务。

## 构建、核对和证据

```powershell
# 使用本机 Visual Studio 的 x64 MSVC，不需要 .NET SDK
powershell.exe -NoProfile -File .\build.ps1

# 开发机可额外执行未修改 Python 原版差分验证；运行包不需要 Python
powershell.exe -NoProfile -File .\build.ps1 -VerifyPython -VerifyDriverAbi
```

本地已完成：MSVC `/W4 /WX /O2 /MT` 编译；232 项离线检查；27项真实驱动机器码ABI仿真；
七种场景运行未修改原版 Python，与 C++ 比较 PCI/MMIO 写入、PnP、预热和策略操作轨迹。
七种场景的写入偏移、宽度、值与动作顺序一致，含用户所报“链路始终 x4”以及两类清理故障。
轨迹验证不代表不同适配器、线程调度、固件和真实硬件行为也完全相同。

PE 检查确认 x64、CLR 目录为零；导入表为系统自带 DLL（含只读诊断使用的 Wintrust、Wevtapi）。
未静态导入 CLR 或 VC++ 运行库 DLL。`build/pe-audit.json`、`build/native-traces` 可复核。
本地 `list --resources` 已验证；**未加载驱动、未执行 P 系列实机解锁，不保证解决实际 x4。**

Win32=123 修正：内核驱动服务使用不带命令行引号的 `\??\C:\...\SvIoCtrlx64.sys`
原生文件路径；保留空格和中文，启动前回读服务配置核对实际 ImagePath。
失败日志会包含服务名、实际路径和系统错误码；不把路径错误统称为签名/HVCI 阻止。

源码：`engine.cpp` 是核心流程；`windows_io.cpp` 是受限适配层；`platform.cpp` 负责设备/资源、
MCFG、恢复文件；`driver.cpp` 是后端服务/IOCTL，`driver_protocol.cpp` 是各驱动协议；
`nvidia.cpp` 是 NVML/CUDA；`tests.cpp` 是模拟验证；`verify_driver_abi.py` 是离线驱动机器码验证。
第三方 SYS 保持用户已有原始字节；权利及再分发限制以厂商条款为准。
