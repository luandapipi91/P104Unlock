' C:\PSeriesUnlock\launch-hidden.vbs
' 无窗口启动器：由计划任务调用，路径无关（自动取自身所在目录）。
Option Explicit
Dim fso, here, sh, cmd
Set fso = CreateObject("Scripting.FileSystemObject")
here = fso.GetParentFolderName(WScript.ScriptFullName)
Set sh = CreateObject("WScript.Shell")
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & here & "\unlock-x16.ps1"""
sh.Run cmd, 0, False
