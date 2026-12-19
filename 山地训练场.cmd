@echo off
setlocal
powershell.exe -NoProfile -File "%~dp0tools\motion.ps1" mountain
if errorlevel 1 pause
