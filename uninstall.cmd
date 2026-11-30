@echo off
setlocal
cd /d "%~dp0"
title PSeriesUnlock Uninstaller
net session >nul 2>&1
if %errorlevel%==0 goto :run
echo Requesting administrator rights...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs" >nul 2>&1
exit /b
:run
echo.
echo   1 = Remove the scheduled task only (keep files)
echo   2 = Remove the scheduled task AND delete this folder
echo.
set /p ch=Choose [1/2]: 
echo.
if "%ch%"=="2" goto :withfiles
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1"
goto :end
:withfiles
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1" -RemoveFiles
:end
echo.
pause
