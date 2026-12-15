@echo off
setlocal
set "REF02_COMPATIBILITY=1"
powershell.exe -NoProfile -File "%~dp0tools\motion.ps1" play
if errorlevel 1 pause
