@echo off
setlocal
powershell.exe -NoProfile -File "%~dp0tools\motion.ps1" company
if errorlevel 1 pause
