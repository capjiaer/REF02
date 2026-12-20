# Exercise the resumable terrain runner without touching a real run.
$ErrorActionPreference='Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'tools\terrain_resume.ps1')
$folder = Join-Path $root ("build\resume-test-" + [Guid]::NewGuid().ToString('N'))
$logs = $folder
$script:version = 'a' * 64
$script:starts = 0
$script:fail = $false

function Invoke-MountainChecks([int]$hz, [string]$group, [string[]]$filters, [string]$tag) {
    $log = Join-Path $logs "mountain-$tag-$hz.log"
    if ($tag -like 'version_*') {
        Set-Content -LiteralPath $log -Encoding ascii -Value "TERRAIN_VERSION $script:version"
        return
    }
    if ($filters -notcontains '--body=woman' -or $filters -notcontains '--cm=135') { throw 'Missing profile filters.' }
    $script:starts++
    if ($script:fail) { throw 'Simulated incomplete run.' }
    Set-Content -LiteralPath (Join-Path $folder "mountain-$tag-$hz.jsonl") -Encoding ascii -Value @('{"frame":1}','{"frame":2}')
    Set-Content -LiteralPath $log -Encoding ascii -Value @(
        "TERRAIN_VERSION $script:version",
        'MOUNTAIN_PROFILE woman 135 total=2 t=0.2 errors=0',
        "MOUNTAIN_MATRIX hz=$hz group=$group tested=2 results={} errors=0",
        "OFFICE_OK hz=$hz checks=4"
    )
}

function Test-ProfileCount([int]$expected) {
    $suite = Get-MountainSuiteVersion 60 'cells'
    $result = Invoke-MountainProfile $folder 60 'cells' 'woman' 135 $suite
    if ($result -ne $file -or $script:starts -ne $expected) { throw "Expected $expected runs, got $script:starts" }
}

New-Item -Path $folder -ItemType Directory | Out-Null
$file = Join-Path $folder 'mountain-fixed_cells_woman_135-60.jsonl'
$log = Join-Path $folder 'mountain-fixed_cells_woman_135-60.log'
try {
    Test-ProfileCount 1
    Test-ProfileCount 1
    # Equal line counts do not imply equal output.
    Set-Content -LiteralPath $file -Value @('{"frame":1}','{"frame":9}') -Encoding ascii
    Test-ProfileCount 2
    Set-Content -LiteralPath $file -Value '{"frame":1}' -Encoding ascii
    Test-ProfileCount 3
    Add-Content -LiteralPath $log -Value 'ERROR: after completion' -Encoding ascii
    Test-ProfileCount 4
    $script:version = 'b' * 64
    Test-ProfileCount 5
    Test-ProfileCount 5
    foreach ($field in @('MOUNTAIN_PROFILE','MOUNTAIN_MATRIX','OFFICE_OK')) {
        $raw = Get-Content -LiteralPath $log -Encoding ascii -Raw
        Set-Content -LiteralPath $log -Value ($raw.Replace($field,'missing')) -Encoding ascii
        if (Get-MountainProfileProof $file $log 60 'cells' 'woman' 135 $script:version) { throw "Accepted missing $field" }
        Test-ProfileCount ($script:starts+1)
    }
    if (Get-MountainProfileProof $file $log 60 'cells' 'woman' 120 $script:version) { throw 'Accepted the wrong height.' }
    $script:fail = $true
    Set-Content -LiteralPath $file -Value '' -Encoding ascii
    try {
        Test-ProfileCount 9
        throw 'Interruption not detected.'
    } catch {
        if ($_.Exception.Message -ne 'Simulated incomplete run.') { throw }
    }
    if ([IO.File]::ReadAllText("$file.verified")) { throw 'An interrupted job retained a success marker.' }
    $script:fail = $false
    Test-ProfileCount 10
    Test-ProfileCount 10
    Write-Host 'PROFILE_RESUME_OK'
} finally {
    foreach ($item in @($file,"$file.verified",$log,(Join-Path $folder 'mountain-version_cells-60.log'))) {
        if (Test-Path -LiteralPath $item -PathType Leaf) { Remove-Item -LiteralPath $item }
    }
    if (!(Get-ChildItem -LiteralPath $folder -Force)) { Remove-Item -LiteralPath $folder }
}
