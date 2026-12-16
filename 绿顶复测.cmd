@echo off
setlocal
powershell.exe -NoProfile -File "%~dp0tools\motion.ps1" office -Station 18
if errorlevel 1 pause
