[CmdletBinding()]
param([string]$Bdf = 'auto')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$exe = Join-Path $root 'PSeriesUnlock.exe'
if (!(Test-Path -LiteralPath $exe)) { throw 'PSeriesUnlock.exe not found; extract the complete package first' }
$log = Join-Path $root ('bandwidth-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.txt')
if ($Bdf -ne 'auto' -and $Bdf -notmatch '^0000:[0-9a-fA-F]{2}:[0-1][0-9a-fA-F]\.[0-7]$') { throw 'Invalid BDF' }
$nativeArgs = @('bandwidth')
if ($Bdf -ne 'auto') { $nativeArgs += @('--bdf',$Bdf) }
Write-Host 'PCIe bandwidth test: CUDA only; no read/write driver, no unlock/reset.'
Write-Host 'Close GPU-intensive applications for a repeatable result.'
$code = 1
try {
    $ErrorActionPreference = 'Continue'
    $LASTEXITCODE = 1
    & $exe @nativeArgs 2>&1 | ForEach-Object {
        $line = $_.ToString()
        Add-Content -LiteralPath $log -Value $line -Encoding UTF8
        if ($line -match 'FAILED:|WARNING:') { Write-Host $line -ForegroundColor Red }
        else { Write-Host $line }
    }
    $code = $LASTEXITCODE
} finally { $ErrorActionPreference = 'Stop' }
Add-Content -LiteralPath $log -Value ('exit=' + $code) -Encoding UTF8
Write-Host ('Log: ' + $log)
if ($code -ne 0) { Write-Host 'Bandwidth test failed; see the log above.' -ForegroundColor Red }
exit $code
