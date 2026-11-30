[CmdletBinding()]
param([string]$Bdf = '0000:01:00.0', [switch]$TestPegBundles, [switch]$AutoPeg, [switch]$VerifyOnly, [switch]$ResumeGen2)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (!$admin) {
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $MyInvocation.MyCommand.Path + '" -Bdf "' + $Bdf + '"'
    if ($TestPegBundles) { $arguments += ' -TestPegBundles' }
    if ($AutoPeg) { $arguments += ' -AutoPeg' }
    if ($VerifyOnly) { $arguments += ' -VerifyOnly' }
    if ($ResumeGen2) { $arguments += ' -ResumeGen2' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $arguments
    exit
}
if ($Bdf -ne 'auto' -and $Bdf -notmatch '^0000:[0-9a-fA-F]{2}:[0-1][0-9a-fA-F]\.[0-7]$') { throw 'Invalid BDF' }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$prefix = if ($AutoPeg -or $Bdf -eq 'auto') { 'collect-AutoPEG-' } else { 'collect-Z370-' }
$out = Join-Path $root ($prefix + $stamp)
New-Item -ItemType Directory -Path $out | Out-Null
$exe = Join-Path $root 'PSeriesUnlock.exe'
$script:failures = @()
$script:recoveredFailures = @()
$script:verifiedWidth = 0
$script:speedVerified = $false
function Test-FullUnlockSuccess([bool]$UnlockRequested, [bool]$Gen2Verified, [int]$Width, [int]$FailureCount, [bool]$CleanupWarning) {
    return $UnlockRequested -and $Gen2Verified -and $Width -gt 4 -and $FailureCount -eq 0 -and !$CleanupWarning
}
function Save-Data($Name, [scriptblock]$Action) {
    try {
        & $Action | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out ($Name + '.json')) -Encoding UTF8
    } catch {
        $script:failures += ($Name + ': ' + $_.Exception.Message)
    }
}
function Run-Native($Name, [string[]]$NativeArguments) {
    Write-Host ('Collecting ' + $Name + ' ...')
    $old = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $exe @NativeArguments 2>&1 | Out-File -LiteralPath (Join-Path $out ($Name + '.txt')) -Encoding UTF8
        $code = $LASTEXITCODE
        $script:nativeExit = $code
        Get-Content -LiteralPath (Join-Path $out ($Name + '.txt')) -Encoding UTF8 |
            Where-Object { $_ -match 'WARNING:.*temporary driver cleanup incomplete' } |
            ForEach-Object { Write-Host $_ -ForegroundColor Red }
        ('exit=' + $code) | Set-Content -LiteralPath (Join-Path $out ($Name + '.exit.txt'))
        if ($code -ne 0) { $script:failures += ($Name + ': exit ' + $code) }
    } finally { $ErrorActionPreference = $old }
}
if ($ResumeGen2) {
    Write-Host 'Speed-only continuation at existing x4/x8/x16; no SBR/PnP restart or width writes.' -ForegroundColor Yellow
} elseif ($TestPegBundles -and !$VerifyOnly) {
    Write-Host 'EXPERIMENT: try maximum width, then independent Gen2 at actual x4/x8/x16; verify CUDA.' -ForegroundColor Yellow
    Write-Host 'GPU clients may be interrupted. Opened groups are retained; originals archived.'
} else {
    Write-Host 'Collection/verification: no unlock, reset, retrain, MMIO or PCI writes.'
}
Write-Host 'A temporary driver service is loaded for status reads.'
Run-Native 'devices' @('list','--resources')
if ($Bdf -eq 'auto') {
    $listing = Get-Content -LiteralPath (Join-Path $out 'devices.txt') -Raw -Encoding UTF8
    $pattern = '(?mi)^([0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7])[^\r\n]*\r?\n\s+PCI\\VEN_10DE&DEV_(?:1B07|1B87|1BC7|1C07|1C09)&'
    $matchesFound = [regex]::Matches($listing,$pattern)
    if ($matchesFound.Count -ne 1) {
        $selectionError = 'Auto selection matched ' + $matchesFound.Count + ' P-series GPUs; exactly one is required. Supported: P102-100 (1B07), P104-100 (1B87), P104-101 (1BC7), P106-100 (1C07), P106-090 (1C09). For multiple cards, run Auto-Unlock.cmd -Bdf 0000:01:00.0 with the target BDF from devices.txt.'
        $selectionError | Set-Content -LiteralPath (Join-Path $out 'selection-error.txt')
        Write-Host $selectionError -ForegroundColor Red
        Compress-Archive -LiteralPath $out -DestinationPath ($out + '.zip')
        Write-Host ('Selection failed. Saved: ' + $out + '.zip')
        Read-Host 'Press Enter to close'
        exit 1
    }
    $Bdf = $matchesFound[0].Groups[1].Value
    Write-Host ('AUTO GPU: ' + $Bdf)
}
Save-Data 'platform' {
    [ordered]@{
        Captured = (Get-Date).ToString('o'); Bdf = $Bdf
        Computer = Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer,Model,SystemType
        Board = Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product,Version
        Bios = Get-CimInstance Win32_BIOS | Select-Object Manufacturer,SMBIOSBIOSVersion,Version,ReleaseDate
        Cpu = Get-CimInstance Win32_Processor | Select-Object Name,Manufacturer,ProcessorId
        OS = Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,OSArchitecture
        Video = Get-CimInstance Win32_VideoController | Select-Object Name,PNPDeviceID,DriverVersion,Status,ConfigManagerErrorCode
        Files = Get-FileHash -LiteralPath $exe,(Join-Path $root 'drivers\SvIoCtrlx64.sys') -Algorithm SHA256
    }
}
Save-Data 'pci-devices' {
    Get-CimInstance Win32_PnPEntity -Filter "PNPDeviceID LIKE 'PCI%'" |
        Select-Object Name,PNPDeviceID,Manufacturer,Service,Status,ConfigManagerErrorCode,HardwareID
}
function Save-NativeRecord($Name) {
    try {
        $packedBdf = [Convert]::ToUInt32($Bdf.Substring(5,2),16) * 256 +
                     [Convert]::ToUInt32($Bdf.Substring(8,2),16) * 8 +
                     [Convert]::ToUInt32($Bdf.Substring(11,1),16)
        $record = Join-Path $env:ProgramData ('PSeriesUnlockNative\' + $packedBdf + '.state')
        if (Test-Path -LiteralPath $record) {
            Copy-Item -LiteralPath $record -Destination (Join-Path $out $Name)
        }
    } catch { $script:failures += ($Name + ': ' + $_.Exception.Message) }
}
Save-NativeRecord 'native-record-before.bin'
function Get-StableLinkWidth([string]$Text) {
    $links = [regex]::Matches($Text,'(?m)^RESEARCH decoded [^\r\n]*current=Gen([12])x(4|8|16) training=0')
    if ($links.Count -eq 2 -and $links[0].Groups[1].Value -eq $links[1].Groups[1].Value -and
        $links[0].Groups[2].Value -eq $links[1].Groups[2].Value) {
        return [int]$links[0].Groups[2].Value
    }
    return 0
}
function Complete-RecoveredVerification([int]$Width = 16) {
    $recoverable = @($script:failures | Where-Object { $_ -match '^(unlock-peg-bundles|resume-gen2|verify-after-gen2|verify-retry-\d+): exit ' })
    $script:recoveredFailures += $recoverable
    $script:failures = @($script:failures | Where-Object { $_ -notin $recoverable })
    $script:verifiedWidth = $Width
    $script:speedVerified = $true
    Write-Host ('SPEED VERIFIED: actual Gen2 x' + $Width + '; independent CUDA passed.') -ForegroundColor Green
    if ($Width -gt 4) { Write-Host ('WIDTH UNLOCK SUCCESS: actual x' + $Width + '; exceeded x4.') -ForegroundColor Green }
    else { Write-Host ('WIDTH RESULT: actual x' + $Width + '; x4 limit not exceeded.') -ForegroundColor Yellow }
}
Run-Native 'status-1' @('status','--bdf',$Bdf,'--load-driver','--research')
if ($ResumeGen2) {
    $statusText = Get-Content -LiteralPath (Join-Path $out 'status-1.txt') -Raw -Encoding UTF8
    $actualWidth = Get-StableLinkWidth $statusText
    if ($script:nativeExit -eq 0 -and $actualWidth) {
        Run-Native 'resume-gen2' @('gen2','--bdf',$Bdf,'--load-driver','--allow-busy','--diagnose')
        if ($script:nativeExit -eq 0) {
            Start-Sleep -Seconds 2
            Run-Native 'verify-after-gen2' @('verify','--bdf',$Bdf,'--load-driver','--target-width',[string]$actualWidth)
            if ($script:nativeExit -eq 0) { Complete-RecoveredVerification $actualWidth }
        }
    } else { $script:failures += 'Gen2 continuation requires matching stable x4/x8/x16 links' }
} elseif ($VerifyOnly) {
    $verifyStatus = Get-Content -LiteralPath (Join-Path $out 'status-1.txt') -Raw -Encoding UTF8
    $verifyWidth = Get-StableLinkWidth $verifyStatus
    if ($script:nativeExit -eq 0 -and $verifyWidth) {
        Run-Native 'verify-only' @('verify','--bdf',$Bdf,'--load-driver','--target-width',[string]$verifyWidth)
        if ($script:nativeExit -eq 0) { Complete-RecoveredVerification $verifyWidth }
    } else { $script:failures += 'Verification skipped because initial status failed' }
} elseif ($TestPegBundles) {
    if ($script:nativeExit -eq 0) {
        if ($AutoPeg) {
            Run-Native 'unlock-peg-bundles' @('unlock','--bdf',$Bdf,'--load-driver','--allow-busy','--diagnose','--auto-peg')
        } else {
            Run-Native 'unlock-peg-bundles' @('unlock','--bdf',$Bdf,'--load-driver','--allow-busy','--diagnose','--experimental-width-cycle','peg-bundles')
        }
        $unlockLog = Get-Content -LiteralPath (Join-Path $out 'unlock-peg-bundles.txt') -Raw -Encoding UTF8
        $phaseFailed = $script:nativeExit -ne 0
        $eligible = !$phaseFailed -or $unlockLog.Contains('Link not stable at target x') -or
                    $unlockLog.Contains('CUDA init rc=100') -or $unlockLog.Contains('CUDA create context rc=999') -or
                    $unlockLog.Contains('Target x16 unavailable')
        if ($eligible) {
            Start-Sleep -Seconds 2
            Run-Native 'status-before-gen2-continuation' @('status','--bdf',$Bdf,'--load-driver','--research')
            $currentStatus = Get-Content -LiteralPath (Join-Path $out 'status-before-gen2-continuation.txt') -Raw -Encoding UTF8
            $actualWidth = Get-StableLinkWidth $currentStatus
            if ($script:nativeExit -eq 0 -and $actualWidth) {
                if ($phaseFailed) {
                    Write-Host ('Continuing independent Gen2 at current x' + $actualWidth + '; no SBR/PnP ...')
                    Run-Native 'resume-gen2' @('gen2','--bdf',$Bdf,'--load-driver','--allow-busy','--diagnose')
                    $unlockLog = Get-Content -LiteralPath (Join-Path $out 'resume-gen2.txt') -Raw -Encoding UTF8
                }
                if ($script:nativeExit -eq 0) {
                    Start-Sleep -Seconds 2
                    Run-Native 'verify-after-gen2' @('verify','--bdf',$Bdf,'--load-driver','--target-width',[string]$actualWidth)
                    $unlockLog = Get-Content -LiteralPath (Join-Path $out 'verify-after-gen2.txt') -Raw -Encoding UTF8
                    if ($script:nativeExit -eq 0) { Complete-RecoveredVerification $actualWidth }
                }
            } else {
                $script:failures += 'Independent Gen2 skipped: dual-end link is not stable at matching x4/x8/x16'
                $unlockLog = ''
            }
        }
        if ($script:nativeExit -ne 0 -and $unlockLog.Contains('CUDA create context rc=999')) {
            for ($attempt = 1; $attempt -le 3; $attempt++) {
                Write-Host 'Link may be ready; verifying in a fresh process without another reset ...'
                Start-Sleep -Seconds 2
                Run-Native ('verify-retry-' + $attempt) @('verify','--bdf',$Bdf,'--load-driver','--target-width',[string]$actualWidth)
                if ($script:nativeExit -eq 0) {
                    Complete-RecoveredVerification $actualWidth
                    break
                }
                $retryLog = Get-Content -LiteralPath (Join-Path $out ('verify-retry-' + $attempt + '.txt')) -Raw -Encoding UTF8
                if (!$retryLog.Contains('CUDA create context rc=999')) { break }
            }
        }
    } else {
        $script:failures += 'Experiment skipped because initial status failed'
    }
}
Start-Sleep -Seconds 2
Run-Native 'status-2' @('status','--bdf',$Bdf,'--load-driver','--research')
Save-NativeRecord 'native-record-after.bin'
Save-Data 'video-after' { Get-CimInstance Win32_VideoController | Select-Object Name,PNPDeviceID,DriverVersion,Status,ConfigManagerErrorCode }
@{Failures=$script:failures; RecoveredFailures=$script:recoveredFailures; RequestedWidth=16; VerifiedWidth=$script:verifiedWidth; Gen2Verified=$script:speedVerified; WidthUnlockSucceeded=($script:speedVerified -and $script:verifiedWidth -gt 4); WidthTargetReached=($script:speedVerified -and $script:verifiedWidth -ge 16); VerificationOnly=[bool]$VerifyOnly; HardwareWritesRequested=(([bool]$TestPegBundles -and !$VerifyOnly) -or [bool]$ResumeGen2); SpeedOnlyContinuation=(Test-Path -LiteralPath (Join-Path $out 'resume-gen2.txt')); UnlockExecuted=(Test-Path -LiteralPath (Join-Path $out 'unlock-peg-bundles.txt'))} |
    ConvertTo-Json | Set-Content -LiteralPath (Join-Path $out 'collection-result.json') -Encoding UTF8
$cleanupWarning = [bool](Get-ChildItem -LiteralPath $out -Filter '*.txt' | Select-String -Pattern 'WARNING:.*temporary driver.*cleanup incomplete')
$unlockRequested = [bool]$TestPegBundles -and !$VerifyOnly -and !$ResumeGen2
$fullSuccess = Test-FullUnlockSuccess $unlockRequested $script:speedVerified $script:verifiedWidth $script:failures.Count $cleanupWarning
if ($fullSuccess) {
    # Delete only this run's diagnostic directory; native recovery originals live elsewhere.
    $resolvedRoot = [IO.Path]::GetFullPath($root).TrimEnd('\')
    $resolvedOut = [IO.Path]::GetFullPath($out)
    if ([IO.Path]::GetDirectoryName($resolvedOut) -ne $resolvedRoot -or
        [IO.Path]::GetFileName($resolvedOut) -ne ($prefix + $stamp)) {
        throw 'Collection cleanup path is outside this run directory'
    }
    try {
        Remove-Item -LiteralPath $resolvedOut -Recurse -Force
        Write-Host ('UNLOCK SUCCESS: Gen2 x' + $script:verifiedWidth + ' and CUDA verified. Diagnostic collection discarded.') -ForegroundColor Green
    } catch {
        Write-Host ('UNLOCK SUCCESS; diagnostic cleanup failed: ' + $_.Exception.Message) -ForegroundColor Yellow
        Write-Host ('Collection remains at: ' + $out)
    }
} else {
    $zip = $out + '.zip'
    Compress-Archive -LiteralPath $out -DestinationPath $zip
    Write-Host ('Saved: ' + $zip)
}
if ($script:failures.Count) { Write-Host ($script:failures -join "`n") -ForegroundColor Yellow }
Read-Host 'Press Enter to close'

