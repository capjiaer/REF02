param([ValidateSet('play','studio','company','office','mountain','test-mountain','test-regression','mix','cells','test-cells','test-contacts','test-flights','build','motions','test','editor','film','stunts','compare','sprints','heights','views','actions','terrain','jumps','gaits','mountain-film','cell-film','sweep')][string] $Mode='play',
      [int]$Seed=42013, [ValidateRange(1,10000)][int]$Rounds=6,
      [ValidateSet(30,60,120)][int]$Rate=60, [ValidateSet('all','dragonkin','woman','man')][string]$Body='all',
      [ValidateSet(0,120,135,150,165,180)][int]$Cm=0,
      [ValidateRange(0,34)][int]$Station=0,
      [ValidateSet('all','core','smoke','daily','variants','ledges','skin','angles','rim','pilot','cells')][string]$TerrainSet='all',
      [ValidatePattern('^[a-zA-Z0-9_]+$')][string]$Action,
      [ValidateSet('side')][string]$Family,
      [ValidatePattern('^[a-z_]+$')][string]$Setting,
      [ValidatePattern('^[a-zA-Z0-9_]+$')][string]$RunName,
      [ValidateSet('all','bar','bench','grade','shelf','roof','late','cliff','vanish','join')][string]$Case='all',
      [ValidateScript({ $_ -ge 0 })][int]$RunUpMs=500,
      [switch]$TraceArc,
      [ValidateRange(1,7)][int]$CellMask,
      [switch]$Resume)
$ErrorActionPreference='Stop'
if ($Resume -and ($Mode -ne 'test-mountain' -or $TerrainSet -notin @('all','angles','variants','cells') -or
    $Body -ne 'all' -or $RunName -or $Action -or $Station -or $Family -or $Setting -or $CellMask -or
    $PSBoundParameters.ContainsKey('Cm') -or $PSBoundParameters.ContainsKey('RunUpMs') -or $PSBoundParameters.ContainsKey('Seed'))) {
    throw 'Use -Resume for a full test-mountain run with -TerrainSet all, angles, variants or cells, without replay filters.'
}
if ($TraceArc -and ($Mode -ne 'test-mountain' -or $Action -notin @('air_q','leap_q'))) {
    throw 'Use -TraceArc with test-mountain -Action air_q or -Action leap_q.'
}
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'godot'
$logs = Join-Path $root 'build\logs'

function Invoke-LabGodot([string]$label, [string[]]$parameters, [string]$success='') {
    $file = Join-Path $logs "$label.log"
    Write-Host "Godot / $label"
    # Piped Godot output can use the Windows console code page. For a
    # selected move, read the Chinese station summaries from the UTF-8 log.
    $localized = $label -like 'mountain-replay*' -and $Action
    if ($localized) {
        & $godot --headless --path $project --log-file $file @parameters | Out-Null
    } else {
        & $godot --headless --path $project --log-file $file @parameters | Out-Host
    }
    $status = $LASTEXITCODE
    $result = Get-Content -LiteralPath $file -Encoding UTF8 -Raw
    if ($localized -and $result) { Write-Host $result.TrimEnd() }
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
if ($verify -or $Mode -in @('film','stunts','compare','sprints','heights','terrain','jumps','gaits','mountain-film','cell-film','sweep','test-cells','test-contacts','test-flights','test-mountain','test-regression','views') -or !(Test-Path -LiteralPath (Join-Path $project '.godot\imported'))) {
    New-Item -ItemType Directory -Path $logs -Force | Out-Null
}
$nearby = $Mode -eq 'test-mountain' -and $PSBoundParameters.ContainsKey('Seed')
$mountainMesh = !$nearby -and $Mode -eq 'test-mountain' -and $Rate -eq 120 -and $TerrainSet -in @('all','skin') -and
    $Body -eq 'all' -and !$Station -and !$Action -and !$Family -and !$Setting -and !$RunName -and !$PSBoundParameters.ContainsKey('Cm')
if ($verify -or $Mode -in @('views','actions') -or $mountainMesh -or ($Mode -in @('test-contacts','test-flights') -and $Rate -eq 120)) {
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
function Invoke-CellConfigurationChecks {
    Invoke-LabGodot 'cell-atlas' @('--script','../tests/cell_atlas.gd','--quit-after','900','--','60','--office') '(?s)CELL_MATRIX_OK .*OFFICE_OK'
    Invoke-LabGodot 'cell-parts-menu' @('--script','../tests/cell_parts_menu.gd','--quit-after','900','--','--office') 'PART_MENU .*errors=0'
    Invoke-LabGodot 'cell-sizes' @('--script','../tests/cell_sizes.gd','--quit-after','1800','--','--office') 'PART_SIZE_OK solo=1458 chains=576'
    Invoke-LabGodot 'cell-spec' @('--script','../tests/std_cell_spec.gd','--quit-after','180') 'STD_CELL .*errors=0'
    Invoke-LabGodot 'cell-menu' @('--script','../tests/std_cell_menu.gd','--quit-after','600','--','--office') 'CELL_MENU .*errors=0'
}
function Invoke-CellConnections([string]$hz) {
    Invoke-LabGodot "cell-safety-$hz" @('--script','../tests/cell_safety.gd','--quit-after','900','--',$hz,'--office') '(?s)PART_SAFETY .*errors=0.*OFFICE_OK'
    $playback = @('--script','../tests/cell_playback.gd','--quit-after','1800','--',$hz,'--office')
    if ($hz -eq '120' -and $verify) { $playback += 'skin' }
    foreach ($link in 'company','instant','direct') {
        Invoke-LabGodot "cell-playback-$link-$hz" ($playback + @("--links=$link")) "(?s)CELL_LIVE_OK .*mode=$link n=1152 errors=0.*OFFICE_OK"
    }
    Invoke-LabGodot "cells-$hz" @('--script','../tests/std_cells.gd','--quit-after','900','--',$hz,'--office') '(?s)CELL_ABUT .*errors=0.*OFFICE_OK'
    Invoke-LabGodot "cell-sources-$hz" @('--script','../tests/std_cell_sources.gd','--quit-after','900','--',$hz,'--office') '(?s)CELL_SOURCES .*errors=0.*OFFICE_OK'
}
function Invoke-FlightChecks([string]$hz) {
    $options = @('--quit-after','900','--',$hz,'--office')
    if ($hz -eq '120') { $options += 'skin' }
    Invoke-LabGodot "air-flips-$hz" (@('--script','../tests/air_flips.gd') + $options) '(?s)AIR_PATH .*errors=0.*OFFICE_OK'
    Invoke-LabGodot "flight-reach-$hz" (@('--script','../tests/flight_reach.gd') + $options) '(?s)FLIGHT_REACH .*errors=0.*OFFICE_OK'
    Invoke-LabGodot "side-steps-$hz" (@('--script','../tests/side_steps.gd') + $options) '(?s)SIDE_STEPS .*errors=0.*OFFICE_OK'
}
if ($Mode -eq 'test-flights') {
    Invoke-FlightChecks $Rate
    if ($Rate -eq 120) {
        Invoke-LabBlender 'tests\flip_surface.py' @('flights')
        Invoke-LabBlender 'tests\terrain_contacts.py' @('sides')
    }
    Write-Host 'FLIGHT_CHECKS_OK'
    return
}
function Invoke-BalanceChecks([string]$hz) {
    $argsBalance = @('--script','../tests/ledge_balance.gd','--quit-after','900','--',$hz,'--office','--mountain')
    if ($hz -eq '120') { $argsBalance += 'skin' }
    Invoke-LabGodot "balance-$hz" $argsBalance '(?s)RIM_BALANCE .*errors=0.*OFFICE_OK'
}
function Invoke-ContactChecks([string]$hz) {
    Invoke-LabGodot "low-gaits-$hz" @('--script','../tests/low_gaits.gd','--quit-after','900','--',$hz,'--office') '(?s)LOW_GAITS .*errors=0.*OFFICE_OK'
    $trials = @('--script','../tests/contact_transfers.gd','--quit-after','900','--',$hz,'--office')
    if ($hz -eq '120') { $trials += 'skin' }
    Invoke-LabGodot "contacts-$hz" $trials '(?s)CONTACT_TEST .*errors=0.*OFFICE_OK'
    $trials[1] = '../tests/fall_grabs.gd'
    Invoke-LabGodot "fall-grabs-$hz" $trials '(?s)FALL_GRABS .*errors=0.*OFFICE_OK'
    Invoke-BalanceChecks $hz
}
if ($Mode -eq 'test-contacts') {
    Invoke-ContactChecks $Rate
    if ($Rate -eq 120) {
        Invoke-LabBlender 'tests\contact_surface.py'
        Invoke-LabBlender 'tests\terrain_contacts.py' @('grabs')
        Invoke-LabBlender 'tests\ledge_surface.py'
    }
    Write-Host 'CONTACT_CHECKS_OK'
    return
}
if ($Mode -eq 'test-cells') {
    Invoke-CellConfigurationChecks
    Invoke-CellConnections $Rate
    Write-Host 'CELL_CHECKS_OK'
    return
}
function Invoke-MountainChecks([string]$hz, [string]$group, [string[]]$filters=@(), [string]$tag='') {
    if (!$tag) { $tag = $group }
    $driver = if ($TraceArc) { '../tests/trace_air_route.gd' } else { '../tests/mountain.gd' }
    $options = @('--script',$driver,'--quit-after','1800','--',$hz,'--office','--mountain',"--group=$group","--tag=$tag") + $filters
    if ($group -eq 'skin') { $options += 'skin' }
    Invoke-LabGodot "mountain-$tag-$hz" $options '(?s)MOUNTAIN_MATRIX .*errors=0.*OFFICE_OK'
}
# A full sweep can span millions of manual physics steps. Give each
# body its own Godot process and IK state. Publish the combined JSONL
# only once all three report clean exits, in the normal actor order.
function Invoke-MountainMatrix([int]$hz, [string]$group, [string[]]$filters, [string]$tag) {
    $data = Join-Path $root 'build\validation'
    $parts = @()
    if ($Resume) {
        . (Join-Path $PSScriptRoot 'terrain_resume.ps1')
        $version = Get-MountainSuiteVersion $hz $group
    }
    foreach ($actorId in @('dragonkin','woman','man')) {
        if ($Resume) {
            foreach ($height in @(0,120,135,150,165,180)) {
                $parts += Invoke-MountainProfile $data $hz $group $actorId $height $version
            }
            continue
        }
        $part = "r_${tag}_$actorId"
        if ($tag -like 'replay*') { $part = "${tag}_$actorId" }
        Invoke-MountainChecks $hz $group ($filters + @("--body=$actorId")) $part
        $parts += Join-Path $data "mountain-$part-$hz.jsonl"
    }
    if ($Resume -and (Get-MountainSuiteVersion $hz $group) -ne $version) {
        throw 'Terrain inputs changed during the run. Rerun the same command to refresh affected batches.'
    }
    $target = Join-Path $data "mountain-$tag-$hz.jsonl"
    $temp = "$target.partial"
    $output = [System.IO.File]::Create($temp)
    try {
        foreach ($part in $parts) {
            $inputFile = [System.IO.File]::OpenRead($part)
            try {
                if (!$inputFile.Length) { throw "Empty mountain run $part" }
                $inputFile.CopyTo($output)
            } finally { $inputFile.Dispose() }
        }
    } finally { $output.Dispose() }
    Move-Item -LiteralPath $temp -Destination $target -Force
}
function Invoke-TerrainContract {
    Invoke-LabGodot 'side-contract' @('--script','../tests/side_contract.gd','--quit-after','180') 'SIDE_CONTRACT .*errors=0'
    Invoke-LabGodot 'terrain-contract' @('--script','../tests/terrain_contract.gd','--quit-after','180') 'TERRAIN_CONTRACT .*errors=0'
}
function Invoke-RegressionChecks([string]$hz) {
    Invoke-LabGodot "ledge-layers-$hz" @('--script','../tests/ledge_layers.gd','--quit-after','900','--',$hz,'--office','--mountain') 'LEDGE_LAYERS .*profiles=18 .*errors=0'
    Invoke-LabGodot "link-history-$hz" @('--script','../tests/link_history.gd','--quit-after','900','--',$hz,'--office','--mountain') 'LINK_HISTORY .*errors=0'
    Invoke-LabGodot "view-$hz" @('--script','../tests/view_contract.gd','--quit-after','900','--',$hz,'--office','--mountain') '(?s)VIEW_CONTRACT .*errors=0.*OFFICE_OK'
    Invoke-LabGodot "corner-inputs-$hz" @('--fixed-fps',$hz,'--script','../tests/corner_inputs.gd','--quit-after','15000','--',$hz,'--office','--mountain') 'OFFICE_OK'
    Invoke-LabGodot "framework-$hz" @('--script','../tests/movement_framework.gd','--quit-after','900','--',$hz,'--office') '(?s)MOVEMENT_CONTRACT .*errors=0.*OFFICE_OK'
    Invoke-MountainChecks $hz 'pilot'
}
if ($Mode -eq 'test-regression') {
    Invoke-TerrainContract
    Invoke-RegressionChecks $Rate
    Write-Host 'REGRESSION_OK'
    return
}
if ($Mode -eq 'test-mountain') {
    $filters = @()
    if ($Body -ne 'all') { $filters += "--body=$($Body.ToLowerInvariant())" }
    if ($PSBoundParameters.ContainsKey('Cm')) { $filters += "--cm=$Cm" }
    if ($Station) { $filters += "--lane=$Station" }
    if ($Action) { $filters += "--move=$Action" }
    if ($CellMask) {
        if ($TerrainSet -ne 'cells') { throw 'Use -CellMask with -TerrainSet cells.' }
        $filters += "--mask=$CellMask"
    }
    if ($Family) {
        if ($Action -or $TerrainSet -notin @('all','angles','variants','rim')) { throw 'Use -Family side with all, angles, variants or rim, without -Action.' }
        $filters += '--side=1'
    }
    if ($Setting) {
        if ($TerrainSet -ne 'variants') { throw 'Use -Setting with -TerrainSet variants.' }
        $filters += "--setting=$($Setting.ToLowerInvariant())"
    }
    if ($nearby) { $filters += "--seed=$Seed" }
    if ($PSBoundParameters.ContainsKey('RunUpMs')) { $filters += "--runup=$RunUpMs" }
    $group = $TerrainSet.ToLowerInvariant()
    if ($group -eq 'skin' -and ($Rate -ne 120 -or $filters.Count -or $RunName)) { throw 'Use -TerrainSet skin -Rate 120 without filters.' }
    $tag = if ($nearby) { 'replay_nearby' } elseif ($filters.Count) { 'replay' } else { $group }
    if ($RunName) { $tag = "replay_$RunName" }
    if ($Body -eq 'all' -and $group -in @('all','angles','variants','cells')) {
        Invoke-MountainMatrix $Rate $group $filters $tag
    } else {
        Invoke-MountainChecks $Rate $group $filters $tag
    }
    if ($mountainMesh) {
        if ($group -ne 'skin') { Invoke-MountainChecks $Rate 'skin' }
        Invoke-LabBlender 'tests\terrain_contacts.py' @('hills')
        Invoke-BalanceChecks $Rate
        Invoke-LabBlender 'tests\ledge_surface.py'
    }
    Write-Host 'MOUNTAIN_CHECKS_OK'
    return
}
if ($Mode -eq 'sweep') {
    $options = @('--script','../tests/terrain_sweep.gd','--quit-after','900','--',"$Rate",'--office',"--seed=$Seed","--rounds=$Rounds")
    if ($Body -ne 'all') { $options += "--body=$($Body.ToLowerInvariant())" }
    if ($Cm) { $options += "--cm=$Cm" }
    if ($Case -ne 'all') { $options += "--case=$($Case.ToLowerInvariant())" }
    Invoke-LabGodot "replay-$Rate" $options '(?s)TERRAIN_RESULTS .*errors=0.*OFFICE_OK'
    return
}
if ($verify) {
    foreach ($suite in @('smoke','optical','studio','review','company','preview')) {
        Invoke-LabGodot $suite @('--script',"../tests/$suite.gd",'--quit-after','600') ($suite.ToUpperInvariant() + '_OK')
    }
    Invoke-CellConfigurationChecks
    Invoke-TerrainContract
    Invoke-LabGodot 'preview-sizes' @('--script','../tests/preview.gd','--quit-after','900','--','--office','sizes') 'PREVIEW_SIZES_OK'
    foreach ($hz in @('30','60','120')) {
        Invoke-LabGodot "choices-$hz" @('--script','../tests/choices.gd','--quit-after','900','--',$hz) 'CHOICES_OK'
        Invoke-LabGodot "office-response-$hz" @('--script','../tests/choices.gd','--quit-after','900','--',$hz,'--office') 'CHOICES_OK'
        Invoke-CellConnections $hz
        Invoke-LabGodot "links-$hz" @('--script','../tests/links.gd','--quit-after','900','--',$hz,'--office') 'LINKS_OK'
        Invoke-LabGodot "support-$hz" @('--script','../tests/support.gd','--quit-after','900','--',$hz,'--office') 'SUPPORT_OK'
        Invoke-LabGodot "entries-$hz" @('--script','../tests/flip_entries.gd','--quit-after','900','--',$hz,'--office') 'ENTRY_OK'
        Invoke-LabGodot "wall-jumps-$hz" @('--script','../tests/wall_jumps.gd','--quit-after','900','--',$hz,'--office') 'WALL_INPUT_OK'
        Invoke-LabGodot "air-transfers-$hz" @('--script','../tests/air_transfers.gd','--quit-after','900','--',$hz,'--office') 'AIR_TRANSFER_OK'
        Invoke-FlightChecks $hz
        $courtArgs = @('--script','../tests/office.gd','--quit-after','900','--',$hz,'--office')
        if ($hz -eq '120') { $courtArgs += 'skin' }
        Invoke-LabGodot "office-$hz" $courtArgs 'OFFICE_OK'
        Invoke-LabGodot "sizes-$hz" ($courtArgs + @('sizes')) 'OFFICE_OK'
        $stairArgs = @('--script','../tests/stair_jumps.gd','--quit-after','900','--',$hz,'--office')
        if ($hz -eq '120') { $stairArgs += 'skin' }
        Invoke-LabGodot "stairs-$hz" $stairArgs '(?s)STAIR_RESULT .*errors=0.*OFFICE_OK'
        $flipArgs = @('--script','../tests/flip_routes.gd','--quit-after','900','--',$hz,'--office')
        if ($hz -eq '120') { $flipArgs += 'skin' }
        Invoke-LabGodot "flips-$hz" $flipArgs '(?s)FLIP_TERRAIN .*errors=0.*OFFICE_OK'
        $edgeArgs = @('--script','../tests/edge_flips.gd','--quit-after','900','--',$hz,'--office')
        if ($hz -eq '120') { $edgeArgs += 'skin' }
        Invoke-LabGodot "edges-$hz" $edgeArgs '(?s)SIDE_EDGE .*errors=0.*OFFICE_OK'
        Invoke-RegressionChecks $hz
        Invoke-ContactChecks $hz
        Invoke-MountainChecks $hz 'daily'
        if ($hz -eq '120') { Invoke-MountainChecks $hz 'skin' }
        Invoke-LabGodot "terrain-$hz" @('--script','../tests/terrain_sweep.gd','--quit-after','900','--',$hz,'--office','--rounds=6') '(?s)TERRAIN_RESULTS .*errors=0.*OFFICE_OK'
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
    Invoke-LabBlender 'tests\office_surface.py' @('stairs')
    Invoke-LabBlender 'tests\flip_surface.py'
    Invoke-LabBlender 'tests\contact_surface.py'
    Invoke-LabBlender 'tests\terrain_contacts.py'
    Invoke-LabBlender 'tests\ledge_surface.py'
    Invoke-LabBlender 'tests\ref_surface.py'
    Invoke-LabBlender 'tests\check_surface.py'
    Invoke-LabBlender 'tests\cell_mesh.py'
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
} elseif ($Mode -in @('film','stunts','compare','sprints','heights','terrain','jumps','gaits','mountain-film','cell-film')) {
    & (Join-Path $PSScriptRoot 'record.ps1') -Godot $godot -Project $project -Stunts:($Mode -eq 'stunts') -Compare:($Mode -eq 'compare') -Sprints:($Mode -eq 'sprints') -Heights:($Mode -eq 'heights') -Terrain:($Mode -eq 'terrain') -Jumps:($Mode -eq 'jumps') -Gaits:($Mode -eq 'gaits') -Cells:($Mode -eq 'cell-film') -Mountain:($Mode -eq 'mountain-film')
} elseif ($Mode -eq 'editor') {
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList '--editor --path .' -WindowStyle Normal
} elseif ($Mode -eq 'company') {
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList '--path . -- --company' -WindowStyle Normal
} elseif ($Mode -eq 'studio') {
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList '--path . -- --studio' -WindowStyle Normal
} else {
    $playArgs = '--path .'
    if ($env:REF02_COMPATIBILITY -eq '1') { $playArgs += ' --rendering-method gl_compatibility' }
    if ($Mode -in @('office','mountain')) {
        if ($Mode -eq 'mountain' -and $Station -gt 32) { throw 'Mountain stations run from 1 through 32.' }
        $playArgs += " -- --$Mode"
        if ($Station -gt 0) { $playArgs += " --station=$Station" }
    }
    if ($Mode -eq 'mix') { $playArgs += ' -- --moves' }
    if ($Mode -eq 'cells') { $playArgs += ' -- --office --cells' }
    Start-Process -FilePath $godot -WorkingDirectory $project -ArgumentList $playArgs -WindowStyle Normal
}
