# Shared by the motion lab and the separate character browser.
# Explicit settings precede the legacy REF02 path, PATH and Steam libraries.
function Find-MotionTool([string]$name, [string]$relative, [string]$override) {
    if ($override) {
        return (Get-Item -LiteralPath $override -ErrorAction Stop).FullName
    }
    if ($name -eq 'godot.exe') {
        # Existing REF02 office installs use GODOT_BIN or a standalone build.
        foreach ($path in @($env:GODOT_BIN, 'D:\Apps\Godot\Godot_v4.8-stable_win64.exe')) {
            if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) {
                return (Get-Item -LiteralPath $path).FullName
            }
        }
    }
    $names = if ($name -eq 'godot.exe') { @('godot48.exe','godot4.exe',$name) } else { @($name) }
    foreach ($candidate in $names) {
        $tool = Get-Command $candidate -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($tool) { return $tool.Source }
    }
    $steam = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (!$steam) { $steam = Join-Path ${env:ProgramFiles(x86)} 'Steam' }
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    $locations = @($steam)
    if (Test-Path -LiteralPath $vdf) {
        foreach ($line in Get-Content -LiteralPath $vdf -Encoding UTF8) {
            if ($line -match '"path"\s*"([^"]+)"') { $locations += $Matches[1].Replace('\\','\') }
        }
    }
    foreach ($path in $locations) {
        $file = Join-Path $path "steamapps\common\$relative"
        if (Test-Path -LiteralPath $file -PathType Leaf) { return $file }
    }
    throw "Cannot find $name. Set GODOT_EXE and BLENDER_EXE to your local executables."
}
