[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (!$admin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $MyInvocation.MyCommand.Path + '"')
    exit
}
$out = Join-Path $root ('collect-SplitPEG-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
New-Item -ItemType Directory -Path $out | Out-Null
$exe = Join-Path $root 'PSeriesUnlock.exe'
$failures = @()
Write-Host 'READ-ONLY: collect both Haswell PEG ports and their children; no unlock/reset/PnP/policy writes.'
Write-Host 'A temporary Seavo driver is loaded and cleanup is attempted on exit.'
try {
    [ordered]@{
        Captured=(Get-Date).ToString('o')
        Board=Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product,Version
        Bios=Get-CimInstance Win32_BIOS | Select-Object SMBIOSBIOSVersion,ReleaseDate
        Cpu=Get-CimInstance Win32_Processor | Select-Object Name,ProcessorId
        OS=Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber
        Video=Get-CimInstance Win32_VideoController | Select-Object Name,PNPDeviceID,DriverVersion,Status,ConfigManagerErrorCode
        Files=Get-FileHash -LiteralPath $exe,(Join-Path $root 'drivers\SvIoCtrlx64.sys')
    } | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $out 'platform.json') -Encoding UTF8
} catch { $failures += ('platform: ' + $_.Exception.Message) }
foreach ($operation in @('list','collect-peg')) {
    $nativeArgs = if ($operation -eq 'list') { @('list','--resources') } else { @('collect-peg','--load-driver') }
    $log = Join-Path $out ($operation + '.txt')
    $code = 1
    try {
        $ErrorActionPreference = 'Continue'
        $LASTEXITCODE = 1
        & $exe @nativeArgs 2>&1 | Out-File -LiteralPath $log -Encoding UTF8
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = 'Stop' }
    ('exit=' + $code) | Set-Content (Join-Path $out ($operation + '.exit.txt'))
    Get-Content -LiteralPath $log -Encoding UTF8 | Where-Object { $_ -match 'FAILED:|WARNING:' } |
        ForEach-Object { Write-Host $_ -ForegroundColor Red }
    if ($code -ne 0) { $failures += ($operation + ': exit ' + $code) }
}
@{HardwareRegisterWrites=$false;UnlockExecuted=$false;RecoveryStateChanged=$false;Failures=$failures} |
    ConvertTo-Json | Set-Content (Join-Path $out 'collection-result.json') -Encoding UTF8
Compress-Archive -LiteralPath $out -DestinationPath ($out + '.zip')
Write-Host ('Saved: ' + $out + '.zip')
Read-Host 'Press Enter to close'
if ($failures.Count) { exit 1 }
