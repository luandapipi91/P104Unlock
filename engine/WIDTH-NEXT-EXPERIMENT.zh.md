# 实际始终x4的平台：本轮x16研究

## 先区分三类结果

1. 上游最大x8，显式target8后成功：用户已确认。本类不作为可达x16的证据。
2. x16已形成、Gen2在重载后回落：已做有限的重载后再激活修正，不解释x4宽度失败。
3. 上游报告最大x16，目标改成x8/x16均生效，实际始终x4：本轮重点，包括8086:1901案例。

12600K样例在进入Gen2设置前已经满足实际x16，没有执行宽度SBR流程；
不能据此认定它已证明同一x4卡可被当前流程扩成x16。
另有用户报告同卡换平台成功，支持平台条件优先，但不是当前索泰卡的已完成对照。

## 复跑本地EFI，精化候选

新增脚本analysis/research_failed_width_fixture.py，将失败机已知寄存器值代入原始EFI机器码：
88150=E0000195、8B980=0200A043、宽度目标分别为80089000和80585800。

四个离线用例确认：
- 原始EFI对GP104设备1B87直接拒绝，零写入、零平台链路回调。
- 仅将准入设备设为GP106以检查控制流程时，位7/8已经满足准备条件，WINIDLE字段已经为0；
  该路径仍临时写88150= C0000195（清位29），执行一次平台回调，再恢复E0000195。
- 模拟器明确规定训练结果仍x4，原代码返回失败；这不是任何实机成功证明。
- 复位阶段其他字段尚缺实测，不能假定启用后的只读指纹就是Code22临时窗口内的值。

该结果把“补齐整套EFI准备写入”的宽泛假设，收敛成值得独立验证的位29临时切换候选。
但原代码是GP106分支，不是GP104寄存器语义依据；成功12600K和失败1901最终位29都为1，
不能据此永久清零，更不能声称已经找到根因。需要验证的是训练期间的暂态条件。
本轮没有发布位29写入实验，也没有修改Intel根端口私有寄存器。

## 其他假设与现有反证

- VBIOS请求2：此前.47/1901案例单独加入后仍x4，不能重复包装为新修复。
- 全套XP3G准备：12600K成功样例四个字段均为0，不是普遍必要条件。
- 先Gen2再扩宽：当前代码宽度失败即退出，无法检验这一顺序假设；需要独立设计，尚未验证。
- 单纯关闭ASPM：失败例GPU/root标准ASPM位已为0，候选EFI内部位7/8也已满足。
- 延长/重复复位：没有观测证据支持；本轮未加入循环复位或无限重训。
- 替换RTCore后端：这版2024拒绝BAR恢复和ECAM映射，不能完成当前扩宽事务，与本例训练根因不同。

公开NVIDIA GP10X复位实现说明HOST/ROM初始化与LTSSM Detect存在交互，支持调查初始化上下文，
不证明其SW_RESET/FLR序列可以直接用于本卡Windows扩宽。
更高代CMP的速度/渲染解锁资料也不能作为GP104通道扩宽写入依据。

## 新的可执行采样包

PSeriesUnlock-Native-width-research-win-x64.zip仅增加--diagnose读取：
- 临时BAR/MEM建立后、写宽度前；
- 写宽度/可选VBIOS请求后、关闭MEM和执行LD前；
- 现有Detect后/启用后/超时采样保留。

只要MEM启用，即采XP、WIDTH、88150、WINIDLE、CYA1、LINK_RATE。
原程序只有显式VBIOS实验才采内部字段，普通失败日志缺少最关键的Code22前后状态。
这些新增采样不增加寄存器写入；widen命令本身仍执行原有禁用、SBR和LinkDisable，不是只读命令。
默认不带--diagnose则不增加这些底层读取。

```cmd
PSeriesUnlock.exe widen --bdf 0000:01:00.0 --load-driver --allow-busy --diagnose > width-trace.txt 2>&1
```

只需一次完整日志，重点查看temporary-before-width-write、temporary-after-width-before-link-disable、
after-enable-before-rebind。若临时窗口位29仍为1且宽度保持404，后续可设计一个带持久恢复记录的
单变量清位29实验；如果临时窗口位29已经为0则应降低此候选优先级，不能再盲目补写。

验证：232项离线检查、7条原Python写入轨迹差分、27个驱动机器码ABI用例通过。
新增EFI指纹仿真四例通过。所有硬件结果来自用户日志，开发机未执行驱动加载或GPU写入。

来源与证据：
- failed-width-fixture-efi.json及analysis/research_failed_width_fixture.py。
- 本目录本卡VBIOS解析、同类平台报告、efi-width-reference.json。
- [NVIDIA GP10X复位源码](https://github.com/NVIDIA/open-gpu-kernel-modules/blob/main/src/nvidia/src/kernel/gpu/bif/arch/pascal/kernel_bif_gp10X.c)
