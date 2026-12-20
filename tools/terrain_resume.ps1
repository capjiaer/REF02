# Optional full matrix checkpoints. The caller in motion.ps1 owns the
# Godot invocation and publishes the combined file only after all 18 pass.
function Get-MountainSuiteVersion([int]$hz, [string]$group) {
    # Read the same fingerprint that the real engine emits for each sample.
    # This includes the runtime, body assets, probes and physics backend.
    $probe = "version_$group"
    Invoke-MountainChecks $hz 'all' @('--body=dragonkin','--cm=0','--lane=10','--move=idle') $probe
    $file = Join-Path $logs "mountain-$probe-$hz.log"
    $raw = Get-Content -LiteralPath $file -Encoding UTF8 -Raw
    if ($raw -notmatch '(?m)^TERRAIN_VERSION ([0-9a-f]{64})\r?$') {
        throw "Missing terrain version in $file."
    }
    return $Matches[1]
}

function Get-MountainProfileProof([string]$file, [string]$log, [int]$hz, [string]$group,
                                  [string]$actorId, [int]$height, [string]$version) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf) -or !(Test-Path -LiteralPath $log -PathType Leaf)) { return }
    $raw = Get-Content -LiteralPath $log -Encoding UTF8 -Raw
    if (!$raw -or $raw -match '(?m)^(SCRIPT ERROR|ERROR|WARNING)' -or
        $raw -notmatch "(?m)^TERRAIN_VERSION $version\r?$" -or
        $raw -notmatch "(?m)^OFFICE_OK hz=$hz checks=\d+\r?$" -or
        $raw -notmatch "(?m)^MOUNTAIN_PROFILE $actorId $height total=(\d+) .*errors=0\r?$") { return }
    $count = [int]$Matches[1]
    if ($count -le 0 -or $raw -notmatch "(?m)^MOUNTAIN_MATRIX hz=$hz group=$group tested=$count .*errors=0\r?$") { return }
    if ([IO.File]::ReadAllLines($file).Length -ne $count) { return }
    $fileHash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    $logHash = (Get-FileHash -LiteralPath $log -Algorithm SHA256).Hash
    return "$version $hz $group $actorId $height $count $fileHash $logHash"
}

function Invoke-MountainProfile([string]$data, [int]$hz, [string]$group, [string]$actorId,
                                [int]$height, [string]$version) {
    $id = "fixed_$($group)_$($actorId)_$height"
    $file = Join-Path $data "mountain-$id-$hz.jsonl"
    $log = Join-Path $logs "mountain-$id-$hz.log"
    $receipt = "$file.verified"
    $params = @($file,$log,$hz,$group,$actorId,$height,$version)
    if (Test-Path -LiteralPath $receipt -PathType Leaf) {
        $actual = Get-MountainProfileProof @params
        if ($actual -and [IO.File]::ReadAllText($receipt) -ceq $actual) {
            Write-Host "VERIFIED_PROFILE $hz $group $actorId $height"
            return $file
        }
        # A failed rerun must never inherit the preceding success marker.
        [IO.File]::WriteAllText($receipt, '')
    }
    Invoke-MountainChecks $hz $group @("--body=$actorId","--cm=$height") $id
    $actual = Get-MountainProfileProof @params
    if (!$actual) { throw "Invalid or stale terrain profile. See $log." }
    [IO.File]::WriteAllText($receipt, $actual)
    return $file
}
