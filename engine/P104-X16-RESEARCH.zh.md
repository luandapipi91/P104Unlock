# P104-100 实际 x4：代码、驱动与本卡 VBIOS 研究

最新结论见同目录 `LATEST-FINDINGS.zh.md`：已比较成功卡 VBIOS；
新增 AMD 上游 x8 / 当前 Gen2 x4 的能力解码及 Win10 19045 驱动577的只读诊断。
下文为此前研究记录，不代表所有后续实验已成功。

日期：2026-10-30。对象由用户确认：P104-100；没有在同卡/同槽尝试过 EFI。
输入为用户 10:31:21～10:31:25 日志、本卡 `backup.rom`、本地旧 ROM/EFI、原 Python/C++，
以及 GitHub 上的原始项目和公开驱动资料。没有修改/刷写 ROM，没有执行本机 GPU 写入。

## 结论

目前不能确认唯一根因，但已经找到值得优先验证的**具体软件缺口**：

1. 本卡 VBIOS 初始化脚本对 `0x8C040` 低四位提交 `2`，随后等待 `(XP & 0x1F)==0`。
   Python/C++ 最小扩宽流程只修改宽度目标，走上游 SBR/LD，没有这项内部请求。
2. 同一脚本最后还按 `XP=(XP & 0xFFFF37FF)|0x4800` 处理控制位。
   它会把当前日志中的 `0x80089000` 变成 `0x80085800`；最小流程没有执行这一组动作。
3. 本地 EFI 的宽度路径另外暂存/调整 `0x88150`、`0x8B980`、标准 ASPM；最小流程缺这些步骤。

以上证明“当前流程不是唯一的、已经证实完整的 Pascal 宽度初始化流程”，
**不证明加某一笔就必定 x16，也不证明板卡有16条可用物理通道**。
目前 x16 最大能力已经生效，真正的障碍在实际通道训练/内部重配置条件，而不是再次把 LnkCap 写成16。

## 1. 最新日志能证明什么

| 采样 | GPU | 上游 |
| --- | --- | --- |
| Detect 后、清理前 | LnkCap=00453D01；LnkSta=1041 | LnkCap=0261AD03；LnkSta=5041 |
| NVIDIA 设备重新启用后 | 相同 | 相同 |
| 3秒等待结束 | 相同 | 相同 |

解码：GPU最大 Gen1 x16，上游最大 Gen3 x16；两端实际都是 **Gen1 x4，Training=0**。
GPU和上游的 LnkCap bit20 均为0，不能把不支持的 DLLActive 报告位作为确定的物理断链证据。

因此这次没有证据证明“先扩成 x16，再被 NVIDIA 启用流程降回 x4”：
**驱动重新启用前，首次现有采样就已经是 x4。**
但禁用后的设备仍受 Windows PCI/PnP/平台电源管理影响，不能据此排除所有 Windows 状态影响。

两次 XP 样本 `80085800`、`80089000` 都满足：

```text
value & F8700000 = 80000000       # 原算法的 x16 目标
value & 000C0000 = 00080000       # 当前仍请求 Gen1
value & 0000001F = 00000000       # 此时低位状态机空闲
```

与最大宽度16对应的能力声明已出现，但实际仍x4。这两者不能互相替代。
失败位置仍是 `widen()->wait()`，尚未进入 Gen2 的六项策略、TLS 和 CHANGE_SPEED。
所以这次不能归因于后续 TLS/Gen2 验证；也不能把“先提到 Gen2”当作已证明的必要条件。
详见机器可读的 `latest-log-decoded.json`。

## 2. 本卡 VBIOS 的直接证据

`backup.rom`：263168 字节，带 NVGI 外层封装。

```text
SHA256 ce0b29c080bb23c50a6e5c2e15f06c9752bd11aebf352a75c3b74051995d74fb
PCI ID 10DE:1B87
Version 86.04.7A.00.47
GP104 PG413 SKU 100 VGA BIOS
```

验证了两个 PCIR 映像：legacy 从文件0xA00起，长度0xF200；EFI 从0xFC00起，长度0x10800。
两者按其 PCIR 长度的字节和均为0。BIT 头校验和有效。
实际卡备份与本地旧 `GP104.rom` 共4字节不同，位于文件0x3B088、0x3B09A、0x4001A～0x4001B；
**整个 legacy 区域完全相同**，没有把这些差异误解为 PCIe 算法变化。

采用 Nouveau 的 BIOS init opcode 解释规则，解码 ROM 相对 `0xC98F～0xC9E9`
（备份文件 `0xD38F～0xD3E9`）的19条指令，得到以下关键动作：

| ROM偏移 | 动作/条件 |
| --- | --- |
| C991 | 条件20：`XP & C0000 == 80000`，随后 NOT；控制后面的转换是否执行 |
| C994 | XLAT：从 `88088 >>20` 取当前宽度索引，经表映射到 XP 的目标字段 |
| C9A9 | 条件1F：`88088 & F0000 == 10000`，随后 NOT；控制是否提交下面的请求1 |
| C9AC | `XP=(XP & FFFFFFF0)|1`，条件执行 |
| C9B9 | 条件21轮询：`XP & 1F == 0` |
| **C9BE** | **`XP=(XP & FFFFFFF0)|2`**，此处不在前面的条件分支内 |
| **C9CB** | **再次轮询 `XP & 1F == 0`** |
| C9CF | 对 `8C100` 读改写原值：AND FFFFFFFF、OR 0，不是无条件写0 |
| **C9DC** | **`XP=(XP & FFFF37FF)|4800`** |

对于日志中 Gen1 的条件值，前面的目标转换/请求1分支按条件跳过；
而低四位写2及其完成检查仍在该子程序后半段。
这与“只设置宽度目标，随后期望外部 LD 自动处理一切”的当前最小实现不同。

### 对这段脚本的解释边界

- 可以确定本卡 ROM 中确有这些结构完整的初始化指令，并非简单搜到几个随机 DWORD。
- `0xC94A` 存在 `SUB_DIRECT 0xC98F` 的候选调用，周围是连续的正常 init 指令。
  本轮未构建整份 VBIOS 的完整控制流图，不把候选调用点当作所有启动条件都执行的证明。
- `2` 是已确认的低位请求值；结合状态轮询、宽度目标转换，其是宽度/链路重配置候选。
  尚无针对该 GP104 位域的完整公开官方规格，不仅凭 Volta/Ampere 的枚举给它下绝对定义。
- 原脚本不等于运行时实验配方：它在固件初始化上下文执行，前后还有状态准备。
- ROM 相同不证明 PCB 上额外12条通道、电容、焊点和插槽均可用。

脚本解释依据：[Nouveau init.c](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/nouveau/nvkm/subdev/bios/init.c)
中的 `INIT_NV_REG(6E)`、`INIT_XLAT(96)`、`INIT_CONDITION(75)`、`INIT_NOT(38)`、
`INIT_CONDITION_TIME(56)`；BIT结构由 [envytools bit.c](https://github.com/envytools/envytools/blob/master/nvbios/bit.c) 交叉核对。
解析器和完整结果见 `analyze_vbios.py`、`backup-vbios-analysis.json`、`vbios-comparison.json`。

## 3. GitHub 项目和 NVIDIA 驱动能支持哪些结论

### P104 Gen2 项目验证的是 x4，不是 x16

[skbskhud/p104-gen2-unlock](https://github.com/skbskhud/p104-gen2-unlock)
明确记录 Gen1x4→Gen2x4、0.78→1.55 GB/s；README 明确保持 x4。
不能把这个项目成功当作 x16 控制过程已经正确的证据，也不能靠复用其多次重训保证扩宽。

当前原 Python 核心虽然列出多个P系列ID，但它只是一组待由适配器落实的硬件假设；
离线差分测试证明翻译没有偏离它，不证明它自身的复位与训练假设正确。

### Nouveau 的速率设置不能替代宽度初始化

[gk104.c](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/nouveau/nvkm/subdev/pci/gk104.c)
确认5GT/s目标是 `8C040 & C0000 -> 40000`，再提交低位1。
其 `gk104_pcie_set_link(..., width)` 接口虽然有 width 参数，该实现实际只处理速度，
不能把接口名称当作任意矿卡 x16 实现。该代码是寄存器/算法对照，不是本机 Windows 驱动实测。

### NVIDIA 公开 GP10X 复位代码不支持“SBR等于完整芯片初始化”的假定

[kernel_bif_gp10X.c](https://github.com/NVIDIA/open-gpu-kernel-modules/blob/main/src/nvidia/src/kernel/gpu/bif/arch/pascal/kernel_bif_gp10X.c)
区分 FLR 和 XVE SW_RESET；完整流程还包含 PMC 引擎处理、访问性检查、LTSSM hold 控制和时序。
代码专门说明 HOST/ROM init 与 LTSSM/Detect 存在交互。
这证明复位种类和上下文重要，不能仅因桥 SBR 位被正确置/清就认定 GPU 的内部宽度配置完整重建。
本轮不把 SW_RESET 或 PMC 写入加入工具；没有证据证明那是此卡所需的最小动作。

这些公开文件也不是失败电脑上 `nvlddmkm.sys` 的完整 Windows RM 源码。
本轮没有拿到该机确切驱动二进制，不能声称已反编译并锁定具体驱动函数。
研究采集命令会输出实际驱动/VBIOS版本，避免继续猜测。

### 硬件差异仍然开放

[NVIDIA-patcher issue #87](https://github.com/dartraiden/NVIDIA-patcher/issues/87)
中有用户报告某些技嘉P104板只焊接四条线路；这是用户板卡观察，不是所有P104的统一规格。
其驱动项目的3D解锁也不能视为总线宽度解锁。
本卡厂商/PCB细节和同卡EFI结果未提供，因此不能提前排除这个分支。

## 4. 与本地 EFI 的差异，哪些是真的、哪些不能外推

本地 EFI 核心 `nvpermissive-core-f187900.o` 的 Pascal 宽度分支在模拟执行中确实有：

```text
暂存/调整 88150 bit7、bit8
清理 8B980 的 FF0000 字段
设置 XP 高位宽度目标并检查能力响应
调整 88150 bit29
平台 LD/重新训练回调
核验并恢复临时字段
```

见 `efi-width-reference.json`，本轮重新运行原始机器码得到的写入轨迹。
模拟器只给定“链路仍x4”的假设，返回失败；没有生成虚假的实机成功结果。
该 ELF 原分支针对 GP106；旧修改版把设备白名单扩展到1B87，不等于针对所有GP104验证过。

标准 ASPM 和这些内部临时字段均未出现在当前 Python 宽度流程中。
同一 BAR 地址在不同世代的全部语义不能直接等同：NVIDIA公开 GV100 的 XV0字段
只作为字段命名线索，不能充当 GP104 完整规格。
NVPermissive 的公开 GitHub 仓库本次接口返回404，因此本轮依赖本地发布二进制，不虚称取得最新源码。

## 5. 候选原因及验证优先级

| 候选 | 支持证据 | 尚缺什么 |
| --- | --- | --- |
| 内部宽度/链路请求没有提交 | 本卡 ROM 有请求2和完成轮询；工具只有目标写入/外部LD | 本卡当前目标、控制位的完整只读指纹；单变量实验的实际宽度结果 |
| 复位后控制位/低功耗准备不完整 | ROM有 C800/4800 处理；EFI另有XV0/WINIDLE/ASPM暂存 | 各字段在本机的实值和生命周期，不能把缺写直接当根因 |
| SBR/LD没有建立适合重新扩宽的内部状态 | NVIDIA GP10X复位代码区分多种复位上下文 | 同卡固件期与Windows期对照，不是简单增加SBR次数 |
| 额外12条物理通道不可用/插槽实际受限 | P104板卡差异报道；本卡从未证明实际x16 | PCB/电容/通道和同卡同槽EFI的实际双端状态 |
| 重新启用的 NVIDIA 驱动把x16降成x4 | 当前三处快照均x4，首处早于重新启用 | 当前日志不支持这一特定解释，优先级降低；不等于排除所有Windows并发 |

## 6. 下一步具体做什么

### 第一步：无 GPU 写入的指纹采集

研究版本只新增 `status --research`，**没有向 unlock 添加上述新写入**：

```powershell
.\PSeriesUnlock.exe status --bdf 0000:01:00.0 --load-driver --research 2>&1 |
    Tee-Object -FilePath .\p104-research-status.txt
```

命令本身使用原生 C++，PowerShell 只用于上例保存日志；也可以在CMD直接运行程序。
它加载校验过的临时读写后端服务，但这个 status 路径只读取 GPU/PCI/版本信息，
不改策略、不PnP、不复位、不提交速度/宽度请求、不保存恢复文件，也不创建CUDA上下文。
采集包括：XP、内部活动宽度8C080、8C1C0、88150、8B980、8C100、8C300、Gen2/XP3G准备字段、
双端配置及驱动/VBIOS版本。部分不可访问字段会单独记录，不伪造为0。

### 第二步：针对实际 VBIOS 做单变量实验设计

备份已经证明请求2序列存在，下一项最有价值的软件实验是分离“仅内部请求2”与
“附带88150/WINIDLE/ASPM准备”的效果，每项只跑一次并记录双端实际宽度、内部宽度及恢复。
不能一次堆入所有改动后宣称找到了根因，也不能把忙位自清作为成功条件。
本轮没有把未经实机验证的新写入混入默认工具。

### 第三步：做同卡同槽的固件期对照

如果 Windows 单变量试验仍x4，应在同一张卡、同一插槽、同一连线上核对可信固件期实验的
实际 GPU/上游 LnkSta 和内部 WIDTH，不看“target x16”或返回码。
若EFI仍x4，物理板卡/平台限制的优先级提高；若EFI确实x16，才有更强证据指向Windows初始化条件。
此前另一台机器的成功记录不能替代这个对照。

## 验证与文件

本轮：解析了本卡 ROM/PCIR/BIT/条件/片段，验证与旧ROM的逐字节差异；
复跑本地EFI机器码的受控模拟；研究工具编译109项离线检查及7种原Python差分通过。
这些检查不证明实机x16可达。研究包只新增只读采集，默认解锁控制轨迹不变。

- `backup-vbios-analysis.json`：本卡完整解析结果。
- `vbios-comparison.json`：与GP104.rom的4字节差异。
- `latest-log-decoded.json`：最新日志字段解码。
- `efi-width-reference.json`：原始EFI机器码的合成测试轨迹。
- `sources/`：此次取得的公开源文件。
- `analyze_vbios.py`：离线复查脚本，不是运行包依赖。
