@echo off
setlocal
cd /d "%~dp0"
title PSeriesUnlock Installer
net session >nul 2>&1
if %errorlevel%==0 goto :run
echo Requesting administrator rights...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs" >nul 2>&1
exit /b
:run
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
if errorlevel 1 echo.
if errorlevel 1 echo Installation FAILED - see install-report.txt
echo.
pause
