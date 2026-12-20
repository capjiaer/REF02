# Invoked by motion.ps1 film, stunts, compare, sprints, heights, terrain, mountain-film, cell-film, jumps or gaits. Render only the project.
param(
    [Parameter(Mandatory=$true)][string] $Godot,
    [Parameter(Mandatory=$true)][string] $Project,
    [switch] $Stunts,
    [switch] $Compare,
    [switch] $Sprints,
    [switch] $Terrain,
    [switch] $Mountain,
    [switch] $Jumps,
    [switch] $Gaits,
    [switch] $Cells,
    [switch] $Heights
)
$ErrorActionPreference = 'Stop'
if ($env:FFMPEG_EXE) {
    $encoder = (Get-Item -LiteralPath $env:FFMPEG_EXE).FullName
} else {
    $encoder = (Get-Command ffmpeg.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}
if (!$encoder) { throw 'Set FFMPEG_EXE to a local FFmpeg executable with libx264.' }
# The Steam workstation also has a legacy FFmpeg build on PATH. Logging at
# error level works with both it and newer builds with the banner switch.
$encoders = & $encoder -v error -encoders
if ($LASTEXITCODE -or !($encoders -match '\blibx264\b')) { throw 'FFmpeg needs a libx264 encoder. Check FFMPEG_EXE.' }
$preview = Join-Path (Split-Path -Parent $Project) 'build\preview'
if ($Stunts) { $preview = Join-Path $preview 'stunts' }
if ($Compare) { $preview = Join-Path $preview 'compare' }
if ($Sprints) { $preview = Join-Path $preview 'sprints' }
if ($Cells) { $preview = Join-Path $preview 'cells'; $Heights = $true }
elseif ($Gaits) { $preview = Join-Path $preview 'gaits'; $Heights = $true }
elseif ($Jumps) { $preview = Join-Path $preview 'jumps'; $Heights = $true }
elseif ($Mountain) { $preview = Join-Path $preview 'mountain'; $Heights = $true }
elseif ($Terrain) { $preview = Join-Path $preview 'terrain'; $Heights = $true }
elseif ($Heights) { $preview = Join-Path $preview 'heights' }
New-Item -ItemType Directory -Path $preview -Force | Out-Null
$preview = (Get-Item -LiteralPath $preview).FullName
$run = [Guid]::NewGuid().ToString('N')
$frames = Join-Path $preview "frames-$run"
$log = Join-Path $preview 'showcase.log'
$meta = Join-Path $preview 'chapters.txt'
$video = Join-Path $preview 'motion-lab.mp4'
$stage = Join-Path $preview "motion-$run.mp4"
New-Item -ItemType Directory -Path $frames | Out-Null
Write-Host "Rendering Motion Lab to $frames"
$fps = if ($Heights) { 60 } else { 30 }
$size = if ($Heights) { '1920x1080' } else { '1600x1000' }
$scriptName = if ($Cells) { 'cell_compare.gd' } elseif ($Gaits) { 'gait_compare.gd' } elseif ($Jumps) { 'jump_compare.gd' } elseif ($Mountain) { 'mountain_compare.gd' } elseif ($Terrain) { 'terrain_compare.gd' } elseif ($Heights) { 'height_compare.gd' } elseif ($Compare -or $Sprints) { 'drop_compare.gd' } else { 'showcase.gd' }
$options = '--path . --borderless --position -4200,-3200 --disable-vsync --audio-driver Dummy --resolution ' + $size + ' --fixed-fps ' + $fps + ' --quit-after 12500 --log-file "' + $log + '" --script ../tools/' + $scriptName + ' -- "' + $frames + '"'
if ($Heights) { $options += ' --office' }
if ($Mountain) { $options += ' --mountain' }
if ($Stunts) { $options += ' 1 0 0 --stunts' }
if ($Sprints) { $options += ' 1 --sprints' }
$game = Start-Process -FilePath $Godot -ArgumentList $options -WindowStyle Hidden -WorkingDirectory $Project -PassThru -Wait
$lines = Get-Content -LiteralPath $log -Encoding UTF8 -Raw
if ($game.ExitCode -ne 0 -or $lines -match '(?m)^(SCRIPT ERROR|ERROR):' -or $lines -notmatch '(?m)^FILM_OK frames=(\d+)') {
    throw "Rendering failed. See $log"
}
$count = [int]$Matches[1]
$files = @(Get-ChildItem -LiteralPath $frames -Filter '*.jpg' -File)
if ($files.Count -ne $count) { throw "Incomplete frames in $frames" }
$chapters = [regex]::Matches($lines, '(?m)^CHAPTER \d+ (\d+) ([^\r\n]+)')
if (!$chapters.Count -or $chapters[0].Groups[1].Value -ne '0') { throw "No chapter boundaries in $log." }
$map = @(';FFMETADATA1')
for ($i=0; $i -lt $chapters.Count; $i++) {
    $start = [int]$chapters[$i].Groups[1].Value
    $end = if ($i+1 -lt $chapters.Count) { [int]$chapters[$i+1].Groups[1].Value } else { $count }
    $caption = $chapters[$i].Groups[2].Value
    $map += @('[CHAPTER]', "TIMEBASE=1/$fps", "START=$start", "END=$end", "title=$caption")
}
# FFmpeg keeps the CR in a Windows line ending as part of the chapter title.
[IO.File]::WriteAllText($meta, (($map -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
Write-Host "Encoding $count frames to $video"
# Some Windows image2 builds cannot expand numbered paths containing CJK
# characters. Keep all three encoder arguments relative to the frame folder.
Push-Location -LiteralPath $frames
try {
    $relativeVideo = "../motion-$run.mp4"
    & $encoder -nostdin -v error -framerate $fps -i '%05d.jpg' -f ffmetadata -i '../chapters.txt' -map 0:v:0 -map_chapters 1 -vf 'pad=ceil(iw/2)*2:ceil(ih/2)*2' -c:v libx264 -crf 17 -preset medium -pix_fmt yuv420p -movflags +faststart $relativeVideo
    if ($LASTEXITCODE) { throw "Encoding failed. Check FFMPEG_EXE. Frames kept in $frames" }
    & $encoder -nostdin -v error -xerror -i $relativeVideo -map 0:v:0 -f null -
    if ($LASTEXITCODE) { throw "Decode check failed. Kept $stage and $frames" }
} finally {
    Pop-Location
}
Move-Item -LiteralPath $stage -Destination $video -Force
# The newly created GUID folder is the only source for these individual frame files.
if ((Resolve-Path -LiteralPath $frames).Path -eq (Join-Path $preview "frames-$run")) {
    foreach ($frame in $files) {
        if ($frame.DirectoryName -eq $frames -and $frame.Name -match '^\d{5}\.jpg$') {
            Remove-Item -LiteralPath $frame.FullName
        }
    }
    if (!(Get-ChildItem -LiteralPath $frames -Force)) { Remove-Item -LiteralPath $frames }
}
Write-Host "VIDEO_OK $count frames, $($chapters.Count) chapters. $video"
