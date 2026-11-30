# 本轮新增实机证据与诊断

## AMD 1022:15D3 电脑：此前成功的是 Gen2 x4

用户确认此前“解锁过”指 Gen2 x4，不是 x16。当前日志：

| 端点 | LnkCap | 报告最大能力 | LnkSta | 当前实际链路 |
| --- | --- | --- | --- | --- |
| GPU 10:00.0 | 454c42 | Gen2 x4 | 1042 | Gen2 x4，Training=0 |
| 上游 00:01.1 | 737883 | Gen3 x8 | 3042 | Gen2 x4，Training=0 |

解码公式：速度为低4位；宽度为 `(value >> 4) & 0x3f`；LnkSta bit11 为 Training。
依据 [Linux PCI 寄存器定义](https://github.com/torvalds/linux/blob/master/include/uapi/linux/pci_regs.h)。
最大能力与实际链路不同，单凭该快照不替代负载/数据验证。

原报错 `Initial link unstable or upstream below Gen2 x16` 合并了多种原因。
本例并无正在训练或双端不一致，触发的是上游最大宽度不足16。
工具的 `unlock` 默认目标是 Gen2 x16，`widen` 默认是 x16，不是仅速度解锁。
当前端口能力限制下不能要求实际 x16；机械 x16 插槽不等于电气 x16。
如果继续研究 x16，需要核对 CPU/主板规格、插槽电气通道和 BIOS 分拆配置。
仅凭 1022:15D3 不推断具体 CPU/主板型号，也不承诺这台电脑可以达到 x8。

新版保留对超过上游能力的目标的前置拒绝，错误明确输出上游 BDF、最大能力、当前双端链路，且尚未执行解锁写入。
`status` 和 `status --research` 都增加人可读的当前/最大能力显示。
增加显式 `--target-width 8`：上游至少x8才允许，最终仍检查实际双端x8和CUDA。
默认x16流程不变；没有跳过上游能力检查的强制模式。详见 `BACKENDS.zh.md`。

## 成功卡 GP104-1.rom 与失败卡 backup.rom

- 失败卡版本 86.04.7A.00.47，成功卡版本 86.04.7A.00.19。
- 两份 NVGI 包装内 legacy ROM 的 PCIe 子程序 `[c98f,c9ea)`、条件表 `[49b6,4c26)`、
  XLAT 宽度表 `[4c26,4c39)` 逐字节相同；地址相对去除 a00 包装后的 ROM。
- legacy 区域总计302字节不同；已比对初始化区间 `[847b,c9ea)` 只有4字节不同，
  位于两个 opcode8f RAM_RESTRICT_ZM_REG_GROUP 的 RAM 分组数据。
  寄存器地址分别为 00910204、00914204；组索引1数据为 02559000 → 0266a000。
  这不是已经解码出来的 PCIe 宽度设置差异，不证明改这些数据能解决 x16。
- 成功日志中 GPU LnkSta=1101、上游=7101，证明采样时为 **Gen1 x16**；
  另有独立 CUDA 验证通过，日志明确没有尝试 Gen2。
- 成功日志没有实验开关保护提示、低位 request=2 或对应收尾阶段；
  不能因为目录名含 experimental 就把成功归功于 request=2。
- 用户确认成功与失败发生在不同电脑，尚未完成同卡同槽交换对照；
  不能隔离板卡、平台和其他固件差异，也没有依据直接建议互刷 VBIOS。

可复算证据：`analysis/x16-research-20261030/compare_success_vbios.py` 和同目录
`failed-vs-success-vbios.json`。解析格式参考
[Nouveau init.c](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/nouveau/nvkm/subdev/bios/init.c)。

## Windows 10 22H2 / 19045 的 Win32=577

微软定义 577 为 ERROR_INVALID_IMAGE_HASH：Windows 无法验证文件数字签名。
这台系统不低于工具的 Windows10 目标；降低 EXE 的系统版本要求不会改变内核驱动信任。
驱动 SHA256 固定校验防止错文件，但不能替代目标电脑的内核签名/阻止策略。

本机 SDK signtool `verify /kp /v` 对同一 SvIoCtrlx64.sys 返回成功，
证明本机该次静态验证通过，不能证明另一台电脑必定接受驱动加载。
驱动是 Seavo/DigiCert 交叉签名且有2020年时间戳；不能只看到证书到期日期就断言577根因。
要看目标机失败时间对应的 CodeIntegrity 事件，区分签名链、撤销、策略或阻止规则等原因。

新增命令：

```cmd
PSeriesUnlock.exe driver-diagnose > driver-diagnose.txt 2>&1
```

原生 C++；不需要 .NET 或 PowerShell，不加载驱动、不执行硬件写入、不改安全配置。
读取系统版本/UBR、配置提示、驱动哈希、缓存普通 Authenticode、最近256条 CI 事件中相关项，
并按 ActivityID 包含关联签名事件。配置注册表项不代表运行中策略，也不直接证明拒绝原因。
没有相关事件不代表已获准，日志可能过早被挤出采样窗口；应在加载失败后立即采集。

参考：[错误577定义](https://learn.microsoft.com/en-us/windows/win32/debug/system-error-codes--500-999-)、
[Code Integrity 事件](https://learn.microsoft.com/en-us/windows-hardware/drivers/install/code-integrity-event-log-messages)。

## 构建验证与范围

新增 `--allow-busy` 显式占用适配：准备、禁用/重启前都可允许带图形/计算上下文继续，
同时记录具体NVML查询、返回码和数量；默认仍检查空闲。此选项不结束进程，可能中断显示和CUDA任务，
不覆盖NVML初始化/选卡失败、GPU丢失、身份/资源/设备状态检查或最终CUDA验证。
旧合并报错不能区分“确实存在客户端”和“查询不支持”，新版分别报告。

232项离线检查通过；7种原 Python 差分轨迹通过；27项真实驱动机器码ABI仿真通过。
新增 x8 上游/已有 Gen2 x4 的回归检查：默认x16目标在写入前拒绝，显式x8走对应目标，实际仍x4不报成功。
后端可选Seavo、BS_RCIO、MyDrivers，签名检查和接口仿真不替代目标机的实机加载验证。
本机执行了只读 driver-diagnose；没有在本机加载读写驱动、复位 GPU 或尝试解锁。
默认解锁写入流程保持；未发布新的 DL_UP bit29 写入实验。
