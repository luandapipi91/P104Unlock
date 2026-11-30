@echo off
setlocal
cd /d "%~dp0"
title PSeriesUnlock - link status
echo ================ current PCIe link (nvidia-smi) ================
"%WINDIR%\System32\nvidia-smi.exe" --query-gpu=name,pci.bus_id,pcie.link.gen.current,pcie.link.gen.max,pcie.link.width.current,pcie.link.width.max --format=csv 2>nul
if errorlevel 1 echo (nvidia-smi not found - NVIDIA driver issue)
echo.
echo ================ last run result ================
if exist "%~dp0last-result.txt" (
  type "%~dp0last-result.txt"
) else (
  echo (no run recorded yet)
)
echo.
echo   Gen 2 + Width 16 = unlocked
echo.
pause
