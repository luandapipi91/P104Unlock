@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Collect-Z370.ps1" -TestPegBundles -AutoPeg -Bdf auto %*
if errorlevel 1 pause
