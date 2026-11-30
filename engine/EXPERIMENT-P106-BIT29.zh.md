# P106-090 位29临时切换实验

仅限PCI设备10DE:1C09、NVML报告VBIOS86.06.5B.00.0A。该VBIOS版本来自用户指纹，
不代表已解析其ROM。研究依据是原始GP106 EFI控制路径与本机Code22阶段的实测字段。
当前i3-4170/8086:0C01案例已经实际Gen2x4，失败目标是宽度，未证明能够达到x16。
这一案例也表明此前Intel1901专属的猜测不充分，类似宽度失败跨越了不同CPU/端口和GPU。

执行前保存工作。退出其他解锁/常驻回写程序，在管理员终端运行一次：

```cmd
PSeriesUnlock.exe widen --bdf 0000:01:00.0 --load-driver --allow-busy --experimental-width-bit29 --diagnose > bit29-width.txt 2>&1
```

默认关闭；此参数仅用于widen/unlock。P104、其他VBIOS会在宽度/策略/PnP写入前拒绝。
不允许与P104的--experimental-vbios-width组合。--allow-busy仍可能中断显示/CUDA任务。

实验顺序：
1. 按原流程禁用、SBR、恢复BAR0、仅启用MEM，验证GPU身份和状态机空闲。
2. 写入宽度目标；采原88150位29，保存持久pending记录，再单次清除此位，其他31位保持。
3. 使用原有一次LinkDisable/Detect，不增加循环重训或内部request2。
4. 为恢复短暂打开MEM，按掩码恢复原位29并回读核对；清pending，再清理BAR/MEM并启用显卡。
5. 双端实际宽度持续满足x16且独立CUDA完整数据校验通过，才报告宽度成功。

清位后允许最多3秒只读回读等待，不重复提交写入。正常和可恢复失败均恢复原位29；
恢复失败保持Code22、temporary及pending记录，不会假装完成。用同版程序恢复：

```cmd
PSeriesUnlock.exe recover --bdf 0000:01:00.0 --load-driver
```

新记录格式v4，读取迁移v1/v2/v3；旧EXE不能恢复v4。不要删除未完成的恢复记录或让旧工具接管。
显式recover会在已禁用的本卡临时MEM窗口恢复位29，不重发宽度请求，不自动重跑整个解锁。

若仍x4但日志包含width-bit29-restored及正常清理，这个单变量试验即未解决该平台宽度问题。
若已经x16但启用后变回x4，需另行研究生命周期，而不能通过保留清零状态掩盖问题。
此版本不验证脱离原宽度目标/时序的其他EFI流程，不能视为完整EFI移植。

没有实机成功保证。开发验证覆盖模拟成功、仍x4、恢复失败保持禁用、显式恢复辅助、
P104拒绝和v1/v2/v3迁移；默认路径仍按原Python差分核对。
