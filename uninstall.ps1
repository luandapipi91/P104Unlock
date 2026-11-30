# =====================================================================
#  PSeriesUnlock 卸载：删除开机任务（可选连同本文件夹一起删除）
# =====================================================================
param([switch]$RemoveFiles, [switch]$Yes)

$ErrorActionPreference = 'Continue'
$Root     = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$TaskName = 'PSeriesUnlock-AutoX16'

Write-Host '================================================================'
Write-Host ' PSeriesUnlock 自动解锁 - 卸载'
Write-Host (' 目录: ' + $Root)
Write-Host '================================================================'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host '[错误] 需要管理员权限，请双击 uninstall.cmd（它会自己提权）。'
    exit 1
}

$out = & schtasks.exe /delete /tn $TaskName /f 2>&1
if ($LASTEXITCODE -eq 0) { Write-Host ('[完成] 已删除计划任务 ' + $TaskName) }
else { Write-Host ('[跳过] 计划任务不存在或已删除: ' + ($out -join ' ')) }

if (-not (Test-Path -LiteralPath (Join-Path $Root 'engine'))) {
    Write-Host '[提示] 本目录似乎不是解锁工具的完整目录。'
}

if ($RemoveFiles) {
    # 安全阀：只删「长得像本工具」的目录，避免路径变量出错时误删别的东西
    $looksLikeOurs = (Test-Path -LiteralPath (Join-Path $Root 'unlock-x16.ps1')) -and (Test-Path -LiteralPath (Join-Path $Root 'engine\PSeriesUnlock.exe'))
    if (-not $looksLikeOurs) {
        Write-Host ('[已跳过] 目录不像解锁工具（缺 unlock-x16.ps1 / engine\PSeriesUnlock.exe），为安全起见不删除: ' + $Root)
        exit 0
    }
    if (-not $Yes) {
        $ans = Read-Host '确认要连同本文件夹一起删除吗？重启后立即生效 [y/N]'
        if ($ans -notmatch '^(y|Y)') {
            Write-Host '已取消删除文件，只删除了计划任务。'
            exit 0
        }
    }
    Write-Host '将在 3 秒后删除本文件夹（包括引擎、日志、配置）...'
    Start-Process -FilePath 'cmd.exe' -WindowStyle Hidden -ArgumentList '/c', ('timeout /t 3 >nul & rd /s /q "' + $Root + '"')
} else {
    Write-Host ''
    Write-Host '文件已保留。若想彻底清除，手动删除整个文件夹即可：'
    Write-Host ('  ' + $Root)
    Write-Host '(不要删除 C:\ProgramData\PSeriesUnlockNative，那是寄存器原值备份)'
}
Write-Host '================================================================'
