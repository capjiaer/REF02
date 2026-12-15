@echo off
setlocal
powershell.exe -NoProfile -File "%~dp0tools\motion.ps1" views
if errorlevel 1 (
    pause
    exit /b 1
)
start "" "%~dp0build\views"
