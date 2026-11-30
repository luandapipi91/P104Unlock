@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Collect-Z370.ps1" -ResumeGen2 -Bdf auto %*
if errorlevel 1 pause
