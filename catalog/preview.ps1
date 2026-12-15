param([ValidateSet('view', 'check', 'build')][string] $Mode = 'view')
$ErrorActionPreference = 'Stop'
$viewer = Join-Path $PSScriptRoot 'viewer'

. (Join-Path $PSScriptRoot '..\tools\engine_paths.ps1')

$godot = Find-MotionTool 'godot.exe' 'Godot Engine\godot.windows.opt.tools.64.exe' $env:GODOT_EXE
if ($Mode -eq 'view') {
    Start-Process -FilePath $godot -WorkingDirectory $viewer -ArgumentList '--path . --audio-driver Dummy' -WindowStyle Normal
    return
}
if ($Mode -eq 'build') {
    $blender = Find-MotionTool 'blender.exe' 'Blender\blender.exe' $env:BLENDER_EXE
    foreach ($source in @('build.py','ref02_fox.py')) {
        & $blender --background --factory-startup --disable-autoexec --python-exit-code 2 --python (Join-Path $PSScriptRoot $source) | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Sample rebuild failed. See $source" }
    }
}
foreach ($script in @('check.gd', 'interaction.gd')) {
    & $godot --headless --path $viewer --script $script | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Sample test failed: $script" }
}
