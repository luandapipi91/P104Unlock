@echo off
setlocal
cd /d "%~dp0"
title PSeriesUnlock - re-unlock now
echo Running unlock now, please click "Yes" on the UAC prompt...
powershell -NoProfile -Command "Start-Process powershell -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','%~dp0unlock-x16.ps1'"
echo.
if exist "%~dp0last-result.txt" type "%~dp0last-result.txt"
echo.
pause
