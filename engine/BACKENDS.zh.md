# x8 测试与可选驱动后端

## 2026-10-30 实机兼容性更新

用户反馈 BS_RCIO/MyDrivers 已被系统阻止加载；不再将这两个后端推荐为新系统的兼容方案。
下表中的签名通过仅是此前本机静态检查结果，不代表目标系统准许加载。

新收到的 Seavo 诊断中，哈希匹配、普通 Authenticode 结果为0，但关联的3004/3089事件
包含 `VerificationError=15`（WHQL检查失败）、`ValidatedSigningLevel=1`（没有签名满足当前策略）。
SecureBoot配置为1、HVCI配置为1；Blocklist配置项为0并不能解除独立的内核签名要求。
这份日志证明本次Seavo签名级别验证失败，不能把原因等同于二进制损坏或仅证书过期。
参考：[微软CI字段说明](https://learn.microsoft.com/en-us/windows/security/threat-protection/windows-defender-application-control/event-tag-explanations)。

其余候选的本机 SDK `signtool verify /kp` 检查：ControlCenter 返回800B0101，
SysInfoX64返回80096005，RTCore64_MSI_2024不能链接到Microsoft根证书。
这些结果不支持将其作为兼容该系统的替代驱动，也没有为它们增加新适配。

现有EXE及 `--allow-busy` 不能修复SYS的内核签名资格。后续兼容方案需要厂商提供的合规签名后端，
或实现仅允许访问目标设备/特定寄存器的专用驱动，验证HVCI兼容性并完成微软签名/发布流程。
不能把未签名的新SYS宣称为现成可用的替代品。

注：诊断末尾的“Windows10 build19045”是旧版本的固定提示，不是检测到的版本。
应以该机实际Build/DisplayVersion和CI事件判断；本次附件为Build26100/24H2。

## 目标宽度

`unlock` 默认是 Gen2 x16，`widen` 默认只验证实际 x16。
显式 `--target-width 8` 选择 x8 实验；上游必须报告至少 x8、支持所需 Gen2/PCIe能力。
本版把原宽度字段的通道数参数从16改为8（8C040 的 `[31:27]` 为8），
保留原宽度掩码 F8700000、SBR/LD/清理时序和双端实际链路判断，不增加重复重训。
这不是已经实机证明有效的 x8 修复。实际仍 x4、双端不一致、忙位未清或 CUDA 失败均不会报成功。
当前已经实际 x16 时，x8请求保留有效目标16，不降低现有实际链路。

如遇 `GPU has active clients or process query cannot confirm idle`，可显式加 `--allow-busy`：

```cmd
PSeriesUnlock.exe unlock --bdf 0000:01:00.0 --load-driver --target-width 8 --allow-busy --diagnose
```

这一选项也覆盖禁用/重启前的二次占用检查，不自动结束进程；PnP复位可能中断当前图形/CUDA任务、
黑屏或丢失未保存工作。默认仍要求空闲，其他硬件保护及最终链路/CUDA验证保留。
详情见README。占用查询的 NVML 行为见
[NVIDIA官方文档](https://docs.nvidia.com/deploy/nvml-api/latest/api/group__nvmlDeviceQueries.html)。

先保持驱动和其他选项一致，测试基线路径：

```cmd
PSeriesUnlock.exe status --bdf 0000:10:00.0 --load-driver --research > before.txt 2>&1
PSeriesUnlock.exe unlock --bdf 0000:10:00.0 --load-driver --target-width 8 --diagnose > x8.txt 2>&1
PSeriesUnlock.exe status --bdf 0000:10:00.0 --load-driver --research > after.txt 2>&1
```

如只想比较宽度、不激活Gen2，将 `unlock` 改为 `widen`。
需要另测已分析 VBIOS 的 request=2 路径时，再显式加 `--experimental-vbios-width`，
它仍只允许 P104-100 + 86.04.7A.00.47。两种宽度都支持这个选项。

## 后端

| 参数 | 文件 / 设备 | 地址范围 | 本机签名静态检查 |
| --- | --- | --- | --- |
| seavo（默认） | SvIoCtrlx64.sys / SvIoCtrl_1_0_0 | 64位物理地址 | signtool /kp 通过 |
| bsrcio | BS_RCIO64.sys / BS_RCIO | 低于4GiB | Microsoft WHCP 签名，signtool /kp 通过 |
| mydrivers | mydrivers.sys / MyDrivers0_0_1 | 64位物理地址 | Kingsoft 签名，signtool /kp 通过 |

上述范围是本工具使用的已核对接口，不推断驱动其他 IOCTL 的能力。
签名静态检查通过不保证目标机内核策略准许加载；BS_RCIO 不承诺绕过577。
不自动更改 CI、HVCI、安全启动、证书库或阻止策略。

先尝试替代驱动的只读状态，再使用同一后端做解锁：

```cmd
PSeriesUnlock.exe status --bdf 0000:10:00.0 --load-driver --backend bsrcio --research
PSeriesUnlock.exe unlock --bdf 0000:10:00.0 --load-driver --backend bsrcio --target-width 8 --diagnose
```

第三种后端把 `bsrcio` 换成 `mydrivers`，无需手动重命名 sys。
每个文件校验独立固定 SHA256；驱动文件必须与后端匹配。`--driver` 只改变路径，不跳过哈希校验。
已存在所选后端设备时拒绝接管，不停用第三方已有服务。仅停止并删除本次创建的服务。

失败577的电脑可运行：

```cmd
PSeriesUnlock.exe driver-diagnose --backend bsrcio > driver-bsrcio.txt 2>&1
```

此命令本身不加载驱动、不做硬件写入。若选了其他后端，诊断也应带对应后端参数。

## 接口核对

Seavo / MyDrivers：PCI读 9C406144，输入 DWORD BDF/offset；物理读 9C406104，
输入 QWORD地址/DWORD单元大小/DWORD计数1；写 9C40A108 追加精确大小的值。

BS_RCIO：PCI读 226140，输入5个DWORD bus/device/function/offset/size；
物理读 226040，输入DWORD物理地址，输出精确单元；
物理写 226044，输入DWORD物理地址加1/2/4字节值，不使用PCI DWORD读改写模拟WORD。
该接口内部将32位物理地址零扩展，因此高于4GiB的请求必须拒绝。
PCI写仍使用经过 MCFG/独立HAL读取核对的 ECAM，保留精确WORD边界及现有寄存器白名单。

232项离线检查、7种原Python差分及27个驱动机器码ABI仿真用例通过。
ABI仿真执行这3个固定 sys 的真实分发代码，内核导入/IRP/PCI/MMIO全部为合成环境，
覆盖三个后端的1/2/4字节读取、写入、PCI读取，并检查WORD写入未改变相邻字节。
这是开发验证；本机没有加载这些驱动或做 GPU 写入，实机兼容性和 x8 结果仍待测试。

## 跨电脑对照

记录同一张卡标识、VBIOS、主板/CPU、实际插槽和后端，并保存 before/x8/after 日志。
最能隔离问题的是把失败卡装到已经实际达到 x16 的那台电脑、同一个插槽再测。
若同卡换平台可扩宽，平台/槽位因素优先；若多台已验证平台中同一卡始终x4、
对照卡却能扩宽，板卡走线、焊接、接触和固件差异更值得检查，仍不能单凭软件日志确认损坏。
