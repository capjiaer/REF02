@echo off
setlocal
powershell.exe -NoProfile -File "%~dp0catalog\preview.ps1" view
if errorlevel 1 pause
