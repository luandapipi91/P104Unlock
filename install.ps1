# =====================================================================
#  PSeriesUnlock 一键安装：探测显卡 -> 写配置 -> 注册开机任务 -> 首次解锁验证
#  需要管理员权限（install.cmd 会自动提权）
#  路径无关：整个文件夹拷到哪台机器哪个位置，都能直接跑这个脚本。
# =====================================================================
param(
    [switch]$NoFirstRun,
    [string]$Bdf = '',
    [int]$DelaySeconds = 0
)

$ErrorActionPreference = 'Continue'
$Root     = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$Engine   = Join-Path $Root 'engine'
$Exe      = Join-Path $Engine 'PSeriesUnlock.exe'
$Drv      = Join-Path $Engine 'drivers\SvIoCtrlx64.sys'
$Vbs      = Join-Path $Root 'launch-hidden.vbs'
$Run      = Join-Path $Root 'unlock-x16.ps1'
$Cfg      = Join-Path $Root 'config.ini'
$Report   = Join-Path $Root 'install-report.txt'
$TaskName = 'PSeriesUnlock-AutoX16'
$script:Lines = @()

function Say([string]$m) {
    $script:Lines += $m
    Write-Host $m
}

function Get-GpuList {
    $text = (& $Exe 'list' '--resources' 2>&1 | ForEach-Object { $_.ToString() }) -join "`r`n"
    $found = @()
    foreach ($m in [regex]::Matches($text, '(?m)^(?<bdf>[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7])[^\r\n]*\r?\n\s+PCI\\VEN_10DE&DEV_(?<dev>[0-9A-Fa-f]{4})&')) {
        $dev = $m.Groups['dev'].Value.ToUpper()
        if (@('1B07', '1B87', '1BC7', '1C07', '1C09') -contains $dev) {
            $found += [pscustomobject]@{ Bdf = $m.Groups['bdf'].Value; Dev = $dev }
        }
    }
    return $found
}

Say '================================================================'
Say ' PSeriesUnlock 自动解锁 - 安装'
Say (' 目录: ' + $Root)
Say (' 时间: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Say '================================================================'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Say '[错误] 需要管理员权限。请右键 install.cmd -> 以管理员身份运行，或直接双击 install.cmd（它会自己提权）。'
    $script:Lines | Out-File -LiteralPath $Report -Encoding UTF8
    exit 1
}

# ---------- 1. 检查引擎完整性 ----------
Say ''
Say '[1/5] 检查解锁引擎'
$missing = @()
if (-not (Test-Path -LiteralPath $Exe)) { $missing += $Exe }
if (-not (Test-Path -LiteralPath $Drv)) { $missing += $Drv }
if (-not (Test-Path -LiteralPath $Vbs)) { $missing += $Vbs }
if (-not (Test-Path -LiteralPath $Run)) { $missing += $Run }
if ($missing.Count -gt 0) {
    Say '[错误] 缺少文件，请把整个文件夹完整拷贝（不要只拷一部分）：'
    foreach ($f in $missing) { Say ('       ' + $f) }
    $script:Lines | Out-File -LiteralPath $Report -Encoding UTF8
    exit 1
}
Say ('      engine ok  ' + ([math]::Round(((Get-ChildItem -LiteralPath $Engine -Recurse -File | Measure-Object Length -Sum).Sum / 1MB), 2)) + ' MB')
Say ('      exe sha256 ' + (Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash.Substring(0, 16) + '...')

# ---------- 2. 探测显卡 ----------
Say ''
Say '[2/5] 探测 NVIDIA 矿卡（P102 / P104 / P106）'
$gpus = @(Get-GpuList | Sort-Object Bdf -Unique)
if ($gpus.Count -eq 0) {
    Say '[错误] 没找到受支持的显卡。支持型号: P102-100 / P104-100 / P104-101 / P106-100 / P106-090。'
    Say '       请确认显卡已插好、NVIDIA 驱动已安装，或驱动是否被系统禁用。'
    $script:Lines | Out-File -LiteralPath $Report -Encoding UTF8
    exit 1
}
foreach ($g in $gpus) { Say ('      ' + $g.Bdf + '   DEV_' + $g.Dev) }

$oldCfgBdf = ''
$attempts = '10,30,60'
$lastChance = 0
if (Test-Path -LiteralPath $Cfg) {
    foreach ($line in (Get-Content -LiteralPath $Cfg -ErrorAction SilentlyContinue)) {
        if ($line -match '^\s*Bdf\s*=\s*(\S+)') { $oldCfgBdf = $matches[1] }
        if ($line -match '^\s*TargetWidth\s*=\s*(\d+)') { $targetWidth = [int]$matches[1] }
        if ($line -match '^\s*Attempts\s*=\s*([0-9,\s]+)') { $attempts = $matches[1].Trim() }
        if ($line -match '^\s*LastChanceSeconds\s*=\s*(\d+)') { $lastChance = [int]$matches[1] }
    }
}
if (-not $targetWidth) { $targetWidth = 16 }
if ($DelaySeconds -lt 0) { $DelaySeconds = 0 }

$chosen = ''
if ($Bdf) {
    $chosen = $Bdf
} elseif ($gpus.Count -eq 1) {
    $chosen = $gpus[0].Bdf
} elseif ($oldCfgBdf -and ($gpus | Where-Object { $_.Bdf -eq $oldCfgBdf })) {
    $chosen = $oldCfgBdf
} else {
    Say ''
    Say '      找到多张矿卡，请选择要解锁的那一张（输入序号后回车）:'
    for ($i = 0; $i -lt $gpus.Count; $i++) { Say ('        ' + ($i + 1) + ') ' + $gpus[$i].Bdf + '  DEV_' + $gpus[$i].Dev) }
    $sel = Read-Host '      序号'
    $idx = 0
    if (-not [int]::TryParse($sel, [ref]$idx) -or $idx -lt 1 -or $idx -gt $gpus.Count) {
        Say '[错误] 序号无效，未做任何修改。多卡机器请用：install.cmd -Bdf 0000:02:00.0'
        $script:Lines | Out-File -LiteralPath $Report -Encoding UTF8
        exit 1
    }
    $chosen = $gpus[$idx - 1].Bdf
}
Say ('      目标显卡: ' + $chosen)

# ---------- 3. 预检：驱动能不能加载、链路读得到吗 ----------
Say ''
Say '[3/5] 预检（只读，不改任何寄存器）'
$pf = (& $Exe 'status' '--bdf' $chosen '--load-driver' 2>&1 | ForEach-Object { $_.ToString() })
$pfCode = $LASTEXITCODE
foreach ($l in $pf) { Say ('      ' + $l) }
if ($pfCode -ne 0 -or (($pf -join "`r`n") -notmatch 'Gen[123]x(1|2|4|8|16)')) {
    Say ''
    Say '[错误] 预检失败：驱动加载或链路读取不成功，安装中止。'
    Say '       常见原因：'
    Say '       1) 系统开启了“内存完整性 / 内核隔离（HVCI）”，内核驱动被拦；'
    Say '       2) 安全启动 + 驱动签名策略阻止了 SvIoCtrlx64.sys；'
    Say '       3) 这张卡不在受支持型号内，或显卡被禁用（设备管理器里看有没有感叹号）。'
    Say '       本工具不会修改你的驱动签名策略，请自行确认后再试。'
    $script:Lines | Out-File -LiteralPath $Report -Encoding UTF8
    exit 1
}

# ---------- 4. 写配置 ----------
Say ''
Say '[4/5] 写入配置 config.ini'
(@(
    '; PSeriesUnlock 配置（install.cmd 自动生成，可手动修改后重新运行安装）'
    '; Bdf = 目标显卡的 PCI 地址；多张矿卡时必须写死'
    '; TargetWidth = 目标链路宽度（16 = x16）'
    '; Attempts = 依次在此秒数（从脚本启动算起）尝试解锁，成功即停'
    '; DelaySeconds = 计划任务在登录后多少秒启动（0 = 登录即启动）'
    '; LastChanceSeconds = 所有尝试都失败后再兜底一次的时刻，0 = 不启用'
    ('Bdf=' + $chosen)
    ('TargetWidth=' + $targetWidth)
    ('Attempts=' + $attempts)
    ('DelaySeconds=' + $DelaySeconds)
    ('LastChanceSeconds=' + $lastChance)
) -join "`r`n") | Out-File -LiteralPath $Cfg -Encoding UTF8
Say ('      ' + $Cfg)

# ---------- 5. 注册开机任务 ----------
Say ''
Say '[5/5] 注册开机任务 ' + $TaskName
$null = & schtasks.exe /delete /tn $TaskName /f 2>&1
$delay = '0000:' + $DelaySeconds.ToString('00')
$tr    = 'wscript.exe //nologo //B "' + $Vbs + '"'
$out   = & schtasks.exe /create /tn $TaskName /tr $tr /sc onlogon /delay $delay /rl HIGHEST /f 2>&1
Say ('      ' + ($out -join ' '))
if ($LASTEXITCODE -ne 0) {
    Say '[错误] 计划任务注册失败，安装中止。'
    $script:Lines | Out-File -LiteralPath $Report -Encoding UTF8
    exit 1
}
Say ('      动作: wscript.exe //nologo //B "' + $Vbs + '"')
Say ('      触发: 登录后 ' + $DelaySeconds + ' 秒启动；尝试时刻 t=' + $attempts + 's，成功即停   权限: 最高   窗口: 无')

# ---------- 首次解锁验证 ----------
if (-not $NoFirstRun) {
    Say ''
    Say '首次解锁验证（约 10~20 秒，期间这张卡会短暂掉线）...'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Run | Out-Null
    if (Test-Path -LiteralPath (Join-Path $Root 'last-result.txt')) {
        Say '--- last-result.txt ---'
        foreach ($l in (Get-Content -LiteralPath (Join-Path $Root 'last-result.txt'))) { Say ('      ' + $l) }
    }
}

Say ''
Say '================================================================'
Say ' 安装完成'
Say ' 开机登录后会自动静默解锁，无窗口、无需任何操作。'
Say (' 查看结果: ' + (Join-Path $Root 'last-result.txt'))
Say (' 查看日志: ' + (Join-Path $Root 'logs'))
Say ' 卸载任务: 双击 uninstall.cmd'
Say '================================================================'
$script:Lines | Out-File -LiteralPath $Report -Encoding UTF8
