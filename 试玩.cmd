@echo off
setlocal
powershell.exe -NoProfile -File "%~dp0tools\motion.ps1" play
if errorlevel 1 pause
