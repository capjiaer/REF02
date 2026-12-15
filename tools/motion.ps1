param([ValidateSet('play','studio','company','office','mix','build','motions','test','editor','film','stunts','compare','sprints','heights','views','actions')][string] $Mode='play')
$ErrorActionPreference='Stop'
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'godot'
$logs = Join-Path $root 'build\logs'

function Invoke-LabGodot([string]$label, [string[]]$parameters, [string]$success='') {
    $file = Join-Path $logs "$label.log"
    Write-Host "Godot / $label"
    & $godot --headless --path $project --log-file $file @parameters | Out-Host
    $status = $LASTEXITCODE
    $result = Get-Content -LiteralPath $file -Encoding UTF8 -Raw
    # Godot can return zero on a script error or --quit-after timeout.
    if ($status -ne 0 -or $result -match '(?m)^(SCRIPT ERROR|ERROR):' -or ($success -and $result -notmatch $success)) {
        throw "Godot failed ($label). See $file"
    }
}

function Invoke-LabBlender([string]$file, [string[]]$parameters=@()) {
    & $blender --background --factory-startup --disable-autoexec --python-exit-code 2 --python (Join-Path $root $file) -- @parameters | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Blender failed ($file)." }
}

. (Join-Path $PSScriptRoot 'engine_paths.ps1')

if ($Mode -ne 'actions') {
    $godot = Find-MotionTool 'godot.exe' 'Godot Engine\godot.windows.opt.tools.64.exe' $env:GODOT_EXE
}
$verify = $Mode -in @('test','build','motions')
if ($verify -or $Mode -in @('film','stunts','compare','sprints','heights','views') -or !(Test-Path -LiteralPath (Join-Path $project '.godot\imported'))) {
    New-Item -ItemType Directory -Path $logs -Force | Out-Null
}
if ($verify -or $Mode -in @('views','actions')) {
    $blender = Find-MotionTool 'blender.exe' 'Blender\blender.exe' $env:BLENDER_EXE
    $env:PYTHONUTF8 = '1'
    $env:OPENBLAS_NUM_THREADS = '1'
}
if ($Mode -eq 'actions') {
    Invoke-LabBlender 'tools\actions.py'
    return
}
if ($verify) {
    Invoke-LabBlender 'skeleton\input_manifest.py'
    if ($Mode -eq 'test') { Invoke-LabBlender 'tools\motion_index.py' @('--check') }
}
if ($Mode -in @('build','motions')) {
    $checkout = $root
    $run = [Guid]::NewGuid().ToString('N')
    Invoke-LabBlender 'tools\staging.py' @('prepare',$run,$Mode)
    $root = Join-Path $checkout "build\staging\$run"
    $project = Join-Path $root 'godot'
    $flags = @('--verify')
    if ($Mode -eq 'motions') { $flags += '--motions-only' }
    Invoke-LabBlender 'skeleton\build.py' $flags
    Invoke-LabGodot 'pack' @('--script','res://library/import_motion.gd') 'MOTION_LIBRARY .* true'
}
if ($verify -or !(Test-Path -LiteralPath (Join-Path $project '.godot\imported'))) {
    Invoke-LabGodot 'import' @('--import')
}
if ($verify) {
    foreach ($suite in @('smoke','optical','studio','review','company','preview')) {
        Invoke-LabGodot $suite @('--script',"../tests/$suite.gd",'--quit-after','600') ($suite.ToUpperInvariant() + '_OK')
    }
    Invoke-LabGodot 'preview-sizes' @('--script','../tests/preview.gd','--quit-after','900','--','--office','sizes') 'PREVIEW_SIZES_OK'
    foreach ($hz in @('30','60','120')) {
        Invoke-LabGodot "choices-$hz" @('--script','../tests/choices.gd','--quit-after','900','--',$hz) 'CHOICES_OK'
        Invoke-LabGodot "office-response-$hz" @('--script','../tests/choices.gd','--quit-after','900','--',$hz,'--office') 'CHOICES_OK'
        Invoke-LabGodot "links-$hz" @('--script','../tests/links.gd','--quit-after','900','--',$hz,'--office') 'LINKS_OK'
        Invoke-LabGodot "support-$hz" @('--script','../tests/support.gd','--quit-after','900','--',$hz,'--office') 'SUPPORT_OK'
        Invoke-LabGodot "wall-jumps-$hz" @('--script','../tests/wall_jumps.gd','--quit-after','900','--',$hz,'--office') 'WALL_INPUT_OK'
        Invoke-LabGodot "air-transfers-$hz" @('--script','../tests/air_transfers.gd','--quit-after','900','--',$hz,'--office') 'AIR_TRANSFER_OK'
        $courtArgs = @('--script','../tests/office.gd','--quit-after','900','--',$hz,'--office')
        if ($hz -eq '120') { $courtArgs += 'skin' }
        Invoke-LabGodot "office-$hz" $courtArgs 'OFFICE_OK'
        Invoke-LabGodot "sizes-$hz" ($courtArgs + @('sizes')) 'OFFICE_OK'
        $pairArgs = @('--script','../tests/sequences.gd','--quit-after','900','--',$hz,'--office')
        Invoke-LabGodot "combinations-$hz" $pairArgs 'SEQUENCES_OK'
        Invoke-LabGodot "sized-pairs-$hz" ($pairArgs + @('sizes')) 'SEQUENCES_OK'
        Invoke-LabGodot "merged-$hz" @('--script','../tests/merged.gd','--quit-after','900','--',$hz) 'MERGED_OK'
        Invoke-LabGodot "transitions-$hz" @('--script','../tests/transitions.gd','--quit-after','600','--',$hz) 'TRANSITIONS_OK'
        Invoke-LabGodot "landings-$hz" @('--script','../tests/landings.gd','--quit-after','600','--',$hz) 'LANDINGS_OK'
        Invoke-LabGodot "drop-flips-$hz" @('--script','../tests/drop_flips.gd','--quit-after','600','--',$hz) 'DROP_FLIPS_OK'
    }
    Invoke-LabGodot 'wall_surface' @('--script','../tests/wall_surface.gd','--quit-after','600') 'COURSE_OK'
    Invoke-LabBlender 'tests\office_surface.py'
    Invoke-LabBlender 'tests\office_surface.py' @('sizes')
    Invoke-LabBlender 'tests\ref_surface.py'
    Invoke-LabBlender 'tests\check_surface.py'
    if ($Mode -eq 'test') { Invoke-LabBlender 'tools\height_report.py' }
    if ($Mode -in @('build','motions')) {
        $root = $checkout
        $project = Join-Path $root 'godot'
        Invoke-LabBlender 'tools\staging.py' @('publish',$run,$Mode)
        Invoke-LabBlender 'tools\motion_index.py'
        Invoke-LabGodot 'import-live' @('--import')
        Invoke-LabGodot 'smoke-live' @('--script','../tests/smoke.gd','--quit-after','600') 'SMOKE_OK'
    }
    Write-Host 'MOTION_LAB_OK'
} elseif ($Mode -eq 'views') {
    & (Join-Path $PSScriptRoot 'views.ps1') -Godot $godot -Project $project
    Invoke-LabBlender 'tools\references.py'
} elseif ($Mode -in @('film','stunts','compare','sprints','heights')) {
    & (Join-Path $PSScriptRoot 'record.ps1') -Godot $godot -Project $project -Stunts:($Mode -eq 'stunts') -Compare:($Mode -eq 'compare') -Sprints:($Mode -eq 'sprints') -Heights:($Mode -eq 'heights')
} elseif ($Mode -eq 'editor') {
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList '--editor --path .' -WindowStyle Normal
} elseif ($Mode -eq 'company') {
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList '--path . -- --company' -WindowStyle Normal
} elseif ($Mode -eq 'studio') {
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList '--path . -- --studio' -WindowStyle Normal
} else {
    $playArgs = '--path .'
    if ($env:REF02_COMPATIBILITY -eq '1') { $playArgs += ' --rendering-method gl_compatibility' }
    if ($Mode -eq 'office') { $playArgs += ' -- --office' }
    if ($Mode -eq 'mix') { $playArgs += ' -- --moves' }
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList $playArgs -WindowStyle Normal
}
