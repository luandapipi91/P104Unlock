# Haswell PEG 通道组实验（2026-11-01）

实机已在 ASUS TROOPER B85 / i3-4170 / P104-100、VBIOS 86.04.7a.00.47、NVIDIA 582.99 上，突破实际 x4，达到双端 Gen2 x16 并通过独立 CUDA。尚未验证重启、长期负载和其他平台。

## 已找到的差异

该机根端口 8086:0C01 的前两组 `0x91C/0x93C=6EF8AA78`，后六组 `0x95C..0x9FC`（步长 0x20）为 `EEF8AA78`，只差 bit31。对华硕官方 BIOS 0405 的 SaInitPeim 做离线反汇编及六组机器码仿真后，定位到按通道组数量设置这些 bit31 的例程。

显卡禁用后，临时映射 BAR0、设置 GPU x16 目标，再清除后六组 bit31、执行原来的 LD/Detect，首次读到实际 Gen1 x16。保留开放状态、恢复 BAR/PnP 后，再激活 Gen2，实际 Gen2 x16，独立 CUDA 通过。

## 使用范围与命令

默认关闭，仅接受 P104-100（10DE:1B87）、VBIOS .47、直接上游 Intel 8086:0C01。P106、1901、X99、AMD 不在此实验的写入范围。

以管理员运行：

```powershell
.\PSeriesUnlock.exe status --bdf 0000:01:00.0 --load-driver --research
.\PSeriesUnlock.exe unlock --bdf 0000:01:00.0 --load-driver --experimental-width-cycle peg-bundles --diagnose
```

已有授权的占用场景可另加 `--allow-busy`。不能与 bit29/request2 实验叠加。默认仍要求实际 x16 和独立 CUDA；只修改 LnkCap 不算成功。该参数不会修改 0xC24、BIOS、VBIOS、驱动签名或系统安全策略。

## 恢复语义

通道组开放是需要保留的运行时输出。首次探测曾尝试在 GPU 仍请求 x16 时恢复上游关断位，即使先置 LD，仍导致配置空间不可访问。已移除此自动回关流程，不能使用旧 PSeriesResearch4.exe 的探测模式。

原始值先进入现有 native undo 记录；清理该记录前，另存到 `C:\ProgramData\PSeriesUnlockNative\256.state.peg-original-*`。归档不是可以直接覆盖回当前 state 的文件。

未完成事务使用同版本程序：

```powershell
.\PSeriesUnlock.exe recover --bdf 0000:01:00.0 --load-driver
```

遇到已保存的 Haswell 通道组事务时，recover 会先开放已记录的组以恢复 GPU 访问，再清理 BAR/PnP；不会重新关闭可能正在使用的组。它不是完整硬件回滚，也不保证恢复原始 x4。

## 证据位置

完整报告：`analysis/platform-compare/HASWELL-PEG-BREAKTHROUGH-20261101.zh.md`。
原始机器码、来源固件哈希及仿真：`analysis/platform-compare/haswell-sources/`。
实机采集：`log/remote-b85-20261101/b85-success-20261101.zip`。

该发现证明本次 B85 的上游通道组设置会影响扩宽；不能直接套用到所有 B85/H81，更不能把同一偏移复制到其他 CPU 代际。
