# =====================================================================
#  PSeriesUnlock - 开机静默自动解锁 PCIe 链路（Gen2 x16）
#  本脚本路径无关：整个文件夹拷到任何位置都能用。
#  由计划任务 PSeriesUnlock-AutoX16 -> launch-hidden.vbs 调用（无窗口）。
#
#  调度：从脚本启动算起，在 config.ini 的 Attempts 时刻（默认 10/30/60 秒）
#        依次尝试解锁，任意一次成功就立即停止并退出。
# =====================================================================
$ErrorActionPreference = 'Continue'

$Root   = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$Engine = Join-Path $Root 'engine'
$Exe    = Join-Path $Engine 'PSeriesUnlock.exe'
$LogDir = Join-Path $Root 'logs'
$Cfg    = Join-Path $Root 'config.ini'
$Result = Join-Path $Root 'last-result.txt'
$Stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$Log    = Join-Path $LogDir ('unlock-' + $Stamp + '.log')

$Bdf         = 'auto'
$TargetWidth = 16
$CfgAttempts = ''
$LastChance  = 0
if (Test-Path -LiteralPath $Cfg) {
    foreach ($line in (Get-Content -LiteralPath $Cfg -ErrorAction SilentlyContinue)) {
        if ($line -match '^\s*([A-Za-z]+)\s*=\s*([^;\s]+)') {
            switch ($matches[1].ToLower()) {
                'bdf'               { $Bdf = $matches[2] }
                'targetwidth'       { $TargetWidth = [int]$matches[2] }
                'attempts'          { $CfgAttempts = $matches[2] }
                'lastchanceseconds' { $LastChance = [int]$matches[2] }
            }
        }
    }
}

# 尝试时刻表（秒，从脚本启动算）
$Marks = @(10, 30, 60)
if ($CfgAttempts) {
    $tmp = @()
    foreach ($p in ($CfgAttempts -split '[,;\s]+')) {
        $n = 0
        if ([int]::TryParse($p, [ref]$n) -and $n -gt 0) { $tmp += $n }
    }
    if ($tmp.Count -gt 0) { $Marks = @($tmp | Sort-Object) }
}

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
# 只保留最近一次运行：开工前把所有旧日志清掉
Get-ChildItem -LiteralPath $LogDir -Filter 'unlock-*.log' -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue

$StartAt = Get-Date

function Write-Log([string]$Message) {
    $t = [int]((Get-Date) - $StartAt).TotalSeconds
    ('[' + (Get-Date -Format 'HH:mm:ss') + ' t+' + $t + 's] ' + $Message) |
        Out-File -LiteralPath $Log -Append -Encoding UTF8
}

function Invoke-Engine([string]$Name, [string[]]$EngineArgs) {
    Write-Log ('RUN  ' + $Name + ' :: ' + $Name + ' ' + ($EngineArgs -join ' '))
    $out  = & $Exe @EngineArgs 2>&1 | ForEach-Object { $_.ToString() }
    $code = $LASTEXITCODE
    foreach ($l in $out) { Write-Log ('     ' + $l) }
    Write-Log ('EXIT ' + $Name + ' = ' + $code)
    return @{ Code = $code; Text = ($out -join "`r`n") }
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

function Get-LinkState([string]$Text) {
    $m = [regex]::Matches($Text, '(?m)^RESEARCH decoded [0-9a-fA-F:\.]+ current=(?<gen>Gen[12])x(?<w>4|8|16)')
    if ($m.Count -ge 2 -and $m[0].Groups['gen'].Value -eq $m[1].Groups['gen'].Value -and
        $m[0].Groups['w'].Value -eq $m[1].Groups['w'].Value) {
        return @{ Gen = $m[0].Groups['gen'].Value; Width = [int]$m[0].Groups['w'].Value }
    }
    $m2 = [regex]::Match($Text, '(?m)^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]\s+(?<gen>Gen[12])x(?<w>4|8|16)')
    if ($m2.Success) { return @{ Gen = $m2.Groups['gen'].Value; Width = [int]$m2.Groups['w'].Value } }
    return $null
}

function Test-Unlocked($Link) {
    if (-not $Link) { return $false }
    return ($Link.Gen -eq 'Gen2' -and $Link.Width -ge $TargetWidth)
}

function Write-Result([string]$State, $Link, [string]$Extra) {
    $linkText = if ($Link) { $Link.Gen + 'x' + $Link.Width } else { 'unknown' }
    (@(
        'time='   + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        'machine=' + $env:COMPUTERNAME
        'bdf='    + $Bdf
        'state='  + $State
        'link='   + $linkText
        'log='    + $Log
        'note='   + $Extra
    ) -join "`r`n") | Out-File -LiteralPath $Result -Encoding UTF8
}

Write-Log '=== PSeriesUnlock auto x16 start ==='
Write-Log ('root=' + $Root)
Write-Log ('user=' + $env:USERNAME + ' elevated=' +
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
Write-Log ('schedule: attempt at t=' + ($Marks -join 's/') + 's' +
    $(if ($LastChance -gt 0) { ' , last chance t=' + $LastChance + 's' } else { '' }))

if (-not (Test-Path -LiteralPath $Exe)) {
    Write-Log ('FATAL engine missing: ' + $Exe)
    Write-Result 'failed' $null 'engine missing'
    exit 1
}

# ---------- 选卡：config.ini 没写死或用 auto 时自动探测 ----------
if ($Bdf -eq 'auto' -or $Bdf -notmatch '^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$') {
    $gpus = @(Get-GpuList | Sort-Object Bdf -Unique)
    if ($gpus.Count -eq 1) {
        $Bdf = $gpus[0].Bdf
        Write-Log ('auto selected BDF ' + $Bdf + ' (DEV ' + $gpus[0].Dev + ')')
    } elseif ($gpus.Count -gt 1) {
        Write-Log ('ERROR multiple mining GPUs found (' + (($gpus | ForEach-Object { $_.Bdf }) -join ', ') + '), config.ini 里需要写死 Bdf')
        Write-Result 'failed' $null 'multiple GPUs, set Bdf in config.ini'
        exit 1
    } else {
        Write-Log 'ERROR no supported mining GPU (P102/P104/P106) found'
        Write-Result 'failed' $null 'no supported GPU'
        exit 1
    }
}
Write-Log ('target bdf=' + $Bdf + ' target width=x' + $TargetWidth)

# ---------- 驱动就绪判断 ----------
$smi = $null
foreach ($c in @("$env:WINDIR\System32\nvidia-smi.exe", 'nvidia-smi.exe')) {
    if ($c -eq 'nvidia-smi.exe' -or (Test-Path -LiteralPath $c)) { $smi = $c; break }
}
function Test-DriverReady {
    if (-not $smi) { return $false }
    $probe = & $smi -L 2>&1
    return ($LASTEXITCODE -eq 0 -and (($probe -join '') -match 'GPU'))
}

# ---------- 单次尝试：unlock -> 校验 -> 没到速度再 gen2 -> verify ----------
function Invoke-Attempt([int]$Round) {
    $null = Invoke-Engine 'unlock' @('unlock', '--bdf', $Bdf, '--load-driver', '--allow-busy', '--auto-peg')
    Start-Sleep -Seconds 2

    $st   = Invoke-Engine 'status' @('status', '--bdf', $Bdf, '--load-driver', '--research')
    $link = Get-LinkState $st.Text
    Write-Log ('link after unlock: ' + $(if ($link) { $link.Gen + 'x' + $link.Width } else { 'unknown' }))

    if ($link -and -not (Test-Unlocked $link)) {
        Write-Log 'speed-only continuation (gen2 at current width)'
        $null = Invoke-Engine 'gen2' @('gen2', '--bdf', $Bdf, '--load-driver', '--allow-busy')
        Start-Sleep -Seconds 2
        for ($v = 1; $v -le 3; $v++) {
            $vf = Invoke-Engine ('verify' + $v) @('verify', '--bdf', $Bdf, '--load-driver', '--target-width', [string]$link.Width)
            if ($vf.Code -eq 0) { break }
            if ($vf.Text -notmatch 'rc=999') { break }
            Start-Sleep -Seconds 2
        }
        $st   = Invoke-Engine 'status2' @('status', '--bdf', $Bdf, '--load-driver', '--research')
        $link = Get-LinkState $st.Text
        Write-Log ('link after gen2: ' + $(if ($link) { $link.Gen + 'x' + $link.Width } else { 'unknown' }))
    }

    if (Test-Unlocked $link) {
        $vf = Invoke-Engine 'final-verify' @('verify', '--bdf', $Bdf, '--load-driver', '--target-width', [string]$TargetWidth)
        Write-Log ('final verify exit=' + $vf.Code)
        return @{ Ok = $true; Link = $link; Note = 'round ' + $Round }
    }
    return @{ Ok = $false; Link = $link; Note = 'round ' + $Round }
}

function Wait-Until([int]$Seconds) {
    $wait = $Seconds - [int]((Get-Date) - $StartAt).TotalSeconds
    if ($wait -gt 0) {
        Write-Log ('waiting ' + $wait + 's to reach t=' + $Seconds + 's')
        Start-Sleep -Seconds $wait
    }
}

# ---------- 按时刻表尝试，成功即停 ----------
$ok   = $false
$link = $null
$note = ''
$round = 0
foreach ($mark in $Marks) {
    if ($ok) { break }
    Wait-Until $mark
    $round++
    $tNow = [int]((Get-Date) - $StartAt).TotalSeconds
    if (-not (Test-DriverReady)) {
        Write-Log ('t+' + $tNow + 's driver not ready, skip this slot')
        $note = 'slot t=' + $mark + 's skipped (driver not ready)'
        continue
    }
    Write-Log ('--- attempt ' + $round + ' at t+' + $tNow + 's (slot ' + $mark + 's) ---')
    $r = Invoke-Attempt $round
    $link = $r.Link
    if ($r.Ok) { $ok = $true; $note = $r.Note + ' at t+' + $tNow + 's'; break }
    Write-Log 'attempt failed, will try the next slot if any'
}

# 可选兜底：三次都失败后，再等一次（默认 0 = 不启用）
if (-not $ok -and $LastChance -gt 0) {
    Wait-Until $LastChance
    $round++
    if (Test-DriverReady) {
        Write-Log ('--- last-chance attempt ' + $round + ' ---')
        $r = Invoke-Attempt $round
        $link = $r.Link
        if ($r.Ok) { $ok = $true; $note = 'last chance' }
    }
}

$state = if ($ok) { 'success' } else { 'failed' }
Write-Log ('RESULT ' + $state + ' link=' + $(if ($link) { $link.Gen + 'x' + $link.Width } else { 'unknown' }) +
    ' attempts=' + $round + ' elapsed=' + [int]((Get-Date) - $StartAt).TotalSeconds + 's')
Write-Result $state $link $note

# 收尾：只保留本次日志
Get-ChildItem -LiteralPath $LogDir -Filter 'unlock-*.log' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -ne $Log } |
    Remove-Item -Force -ErrorAction SilentlyContinue

if ($ok) { exit 0 } else { exit 1 }
