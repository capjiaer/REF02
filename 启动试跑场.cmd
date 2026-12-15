@echo off
setlocal
pushd "%~dp0Godot" || exit /b 1
set "GODOT_APP="
if defined GODOT_BIN if exist "%GODOT_BIN%" set "GODOT_APP=%GODOT_BIN%"
if not defined GODOT_APP if exist "D:\Apps\Godot\Godot_v4.8-stable_win64.exe" set "GODOT_APP=D:\Apps\Godot\Godot_v4.8-stable_win64.exe"
if not defined GODOT_APP for %%G in (godot48.exe godot4.exe godot.exe) do if not defined GODOT_APP if not "%%~$PATH:G"=="" set "GODOT_APP=%%~$PATH:G"
if not defined GODOT_APP (
    echo Godot 4.8 not found. Set GODOT_BIN to your Godot executable
    echo or import Godot\project.godot using Godot 4.8.
    popd
    pause
    exit /b 1
)
start "" "%GODOT_APP%" --path . --rendering-method gl_compatibility
popd
endlocal
