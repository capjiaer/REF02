# Run only from motion.ps1 views. The three-view pass needs a GPU viewport.
param(
    [Parameter(Mandatory=$true)][string] $Godot,
    [Parameter(Mandatory=$true)][string] $Project
)
$ErrorActionPreference = 'Stop'
$log = Join-Path (Split-Path -Parent $Project) 'build\logs\sheets.log'
$options = '--path . --position -4200,-3200 --disable-vsync --audio-driver Dummy --resolution 720x450 --quit-after 1200 --log-file "' + $log + '" --script ../tools/sheets.gd'
$game = Start-Process -FilePath $Godot -ArgumentList $options -WindowStyle Hidden -WorkingDirectory $Project -PassThru -Wait
$lines = Get-Content -LiteralPath $log -Encoding UTF8 -Raw
if ($game.ExitCode -ne 0 -or $lines -match '(?m)^(SCRIPT ERROR|ERROR):' -or $lines -notmatch '(?m)^SHEETS_OK') {
    throw "Reference rendering failed. See $log"
}
Write-Host 'SHEETS_OK'
$log = Join-Path (Split-Path -Parent $Project) 'build\logs\exports.log'
$options = '--path . --position -4200,-3200 --disable-vsync --audio-driver Dummy --resolution 1440x900 --quit-after 1200 --log-file "' + $log + '" --script ../tests/exports.gd'
$game = Start-Process -FilePath $Godot -ArgumentList $options -WindowStyle Hidden -WorkingDirectory $Project -PassThru -Wait
$lines = Get-Content -LiteralPath $log -Encoding UTF8 -Raw
if ($game.ExitCode -ne 0 -or $lines -match '(?m)^(SCRIPT ERROR|ERROR):' -or $lines -notmatch '(?m)^EXPORTS_OK') {
    throw "Interactive capture failed. See $log"
}
Write-Host 'EXPORTS_OK'
