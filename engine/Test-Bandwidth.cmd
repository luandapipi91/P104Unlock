@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Test-Bandwidth.ps1" %*
set "testResult=%errorlevel%"
pause
exit /b %testResult%
