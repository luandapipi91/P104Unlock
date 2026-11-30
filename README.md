# P104Unlock — 矿卡 PCIe Gen2 x16 开机自动解锁

把 NVIDIA P 系列矿卡（P102 / P104 / P106）从出厂的 **Gen1 x4** 解锁到 **Gen2 x16**，
并且**开机自动完成，不需要常驻软件、不需要每次手动点**。

---

## 先说清楚：为什么不能"装一次永久生效"

PCIe 链路速率/宽度是**每次上电重新协商**的。矿卡 VBIOS 把链路限制在 Gen1 x4，
所谓"解锁"是运行时改写 PCIe 寄存器：

- 上游根端口（`0000:00:01.x`）的 LnkCtl
- 显卡 BAR0 内部寄存器 + 配置空间

这些值**断电、重启、驱动重载后必然回到出厂状态**。所以任何"卸载软件后永久 x16"
的说法都不成立——必须每次开机重跑一次。本项目做的就是把它变成开机静默任务：

```
登录 → 无窗口拉起解锁 → 在 t=10s / 30s / 60s 依次造试 → 首次成功就立即退出 → 写日志
```

---

## 支持范围

| 项目 | 说明 |
|---|---|
| 显卡 | P102-100 (1B07)、P104-100 (1B87)、P104-101 (1BC7)、P106-100 (1C07)、P106-090 (1C09) |
| 系统 | Windows 10 / 11 x64 |
| 依赖 | 正常工作的 NVIDIA 驱动（脚本用 `nvidia-smi` 判断驱动是否就绪） |
| 不需要 | .NET、Python、VC++ 运行库、CUDA Toolkit，也不需要原软件常驻 |
| 目标链路 | Gen2 x16（这类矿卡 VBIOS 上限，到不了 Gen3） |

解锁引擎内部对 Intel PEG 通道（`8086:0C01 / 1901 / 1601`）有专门路径，脚本默认带上
`--auto-peg`，在 AMD 等不支持的平台上会自动降级为标准解锁，不影响结果。

---

## 安装（一键）

1. 把**整个文件夹**拷到目标机器的本地固定硬盘（别放 U 盘、别放网络盘，开机任务要读它）
2. 双击 **`install.cmd`** → UAC 点「是」
3. 等它跑完，看到「安装完成」即可

`install.cmd` 会自动完成：

| 步骤 | 动作 |
|---|---|
| 1 | 校验引擎完整性（exe / 驱动 / 脚本齐全，打印 SHA256） |
| 2 | 探测本机矿卡，自动取得它的 PCI 地址（不是写死的 `0000:01:00.0`） |
| 3 | 只读预检：确认解锁驱动能加载、链路读得到（不改任何寄存器） |
| 4 | 生成 `config.ini` |
| 5 | 注册开机任务 `PSeriesUnlock-AutoX16`（登录即启动、最高权限、无窗口） |
| 6 | 立刻解锁一次并打印结果 |

安装日志会写到 `install-report.txt`。

### 多张矿卡

安装时会列出所有受支持的卡并让你选序号；也可以直接指定：

```bat
install.cmd -Bdf 0000:02:00.0
```

改完 `config.ini` 后重新双击 `install.cmd` 即可重建任务。

---

## 验证

```bat
nvidia-smi --query-gpu=pcie.link.gen.current,pcie.link.width.current --format=csv
```

正常输出：

```
pcie.link.gen.current, pcie.link.width.current
2, 16
```

或者直接双击 `check-link.cmd`，一次看链路状态 + 上次运行结果。

`last-result.txt` 每次运行都会覆盖：

```
time=2026-11-30 22:37:43
machine=xxx
bdf=0000:01:00.0
state=success
link=Gen2x16
log=C:\PSeriesUnlock\logs\unlock-20261130-223739.log
note=round 1
```

---

## 文件结构

```
install.cmd          一键安装入口（自动提权）
uninstall.cmd        卸载（1=只删任务  2=连文件夹一起删）
re-unlock.cmd        手动立刻解锁一次
check-link.cmd       查看当前链路 + 上次结果
install.ps1          安装逻辑
uninstall.ps1        卸载逻辑（带"像不像本工具"安全阀，不会误删别的目录）
unlock-x16.ps1       运行时解锁脚本（路径无关）
launch-hidden.vbs    无窗口启动器（wscript 不创建控制台）
config.ini.example   配置模板（安装时自动生成 config.ini）
engine\              解锁引擎 + 驱动 + 原作者文档
logs\                只保留最近一次运行的日志（每次运行前清空）
last-result.txt      最近一次结果
```

`config.ini` 里的键：

```ini
Bdf=0000:01:00.0          ; 目标显卡 PCI 地址
TargetWidth=16            ; 目标链路宽度
Attempts=10,30,60         ; 依次在这些秒数（从脚本启动算）尝试解锁，成功即停
DelaySeconds=0            ; 计划任务在登录后多少秒启动（0 = 登录即启动）
LastChanceSeconds=0       ; 所有尝试都失败后再兜底一次的时刻，0 = 不启用
```

默认就是“登录后立即开始，第 10 秒试第一次，没成再试 30 秒、60 秒，哪次成功就停”。
如果开机后驱动就绪得比较晚（日志里出现 `driver not ready, skip this slot`），把
`Attempts` 调大，例如 `Attempts=20,60,120,180`。

---

## 卸载

双击 `uninstall.cmd`：

- 选 `1`：只删除计划任务，文件保留
- 选 `2`：删除计划任务 + 整个文件夹

想临时关掉，也可以在「任务计划程序」里禁用 `PSeriesUnlock-AutoX16`。

> 不要删除 `C:\ProgramData\PSeriesUnlockNative\<bdf>.state`，那是解锁引擎写入的
> 寄存器原值备份，链路异常中断后靠它恢复。

---

## 常见问题

**安装时预检失败**
说明驱动加载或链路读取没通过，常见原因：

1. 系统开了「内存完整性 / 内核隔离（HVCI）」，内核驱动被拦
2. 安全启动 + 驱动签名策略阻止了 `SvIoCtrlx64.sys`
3. 显卡型号不受支持，或设备管理器里有感叹号

引擎不会修改系统的驱动签名策略，请自行确认后再试。

**开机后没有解锁 / 还是 x4**
先看 `logs\` 里最近那份日志（每行都带 `t+Ns`，能看出卡在哪个时刻）和 `last-result.txt`。
如果日志里出现 `driver not ready, skip this slot`，说明当时 NVIDIA 驱动还没就绯，
把 `config.ini` 里的 `Attempts` 调大（如 `20,60,120,180`）后重跑 `install.cmd`。
想在所有尝试都失败后再补一次，把 `LastChanceSeconds` 设成如 `180`。

**换 Windows 账户登录后不生效**
计划任务挂在当前用户名下、登录时触发。用新账户再跑一次 `install.cmd` 即可。

**解锁瞬间黑屏几秒**
如果这张矿卡正好是显示输出卡，PnP 复位会黑屏几秒，属正常现象。
解锁完成后画面会恢复，未保存的工作可能丢失——所以建议把显示器接核显或另一张卡。

**会不会影响显存频率 / 性能**
引擎在 Gen2 激活后会把 LNKCTL2 的硬件自主变速位恢复，避免显存频率被锁低。
实测运行前建议先看一次基线带宽，解锁后对比。
