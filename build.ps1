# Builds the Bias obfuscator into standalone executables for every Rokit platform
# and packages them as release zips named per the Rokit convention:
#   bias-<version>-<os>-<arch>.zip   (each containing a binary named `bias` / `bias.exe`)
#
# Pipeline: embed config -> bundle (darklua) -> lune build (per target) -> zip.
# Rokit can then install the tool from a GitHub release via `rokit add matpatz/bias`.
param(
    [string]$Version = "2.2.0"
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot

$Lune = Join-Path $env:USERPROFILE ".rokit\bin\lune.exe"
$Darklua = Join-Path $env:USERPROFILE ".rokit\bin\darklua.exe"
$BuildDir = Join-Path $Root "build"
$ReleaseDir = Join-Path $BuildDir "release"

if (-not (Test-Path $Lune)) { throw "lune not found at $Lune (run `rokit install`)" }
if (-not (Test-Path $Darklua)) { throw "darklua not found at $Darklua (run `rokit install`)" }

# 1. Embed the config so standalone builds are self-contained (no Config.json needed).
& $Lune run (Join-Path $Root "scripts\embed-config.luau")
if ($LASTEXITCODE -ne 0) { throw "embed-config failed" }

# 2. Bundle the entire obfuscator into a single self-contained Luau file.
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
& $Darklua process --config (Join-Path $Root ".darklua.bundle.json") (Join-Path $Root "src\cli.luau") (Join-Path $BuildDir "bias.bundle.luau")
if ($LASTEXITCODE -ne 0) { throw "darklua bundle failed" }

# 3. Cross-compile for every Rokit platform.
New-Item -ItemType Directory -Force -Path $ReleaseDir | Out-Null
$Targets = @(
    @{ Target = "windows-x86_64";  Exe = "bias.exe" },
    @{ Target = "windows-aarch64"; Exe = "bias.exe" },
    @{ Target = "macos-x86_64";    Exe = "bias" },
    @{ Target = "macos-aarch64";   Exe = "bias" },
    @{ Target = "linux-x86_64";    Exe = "bias" },
    @{ Target = "linux-aarch64";   Exe = "bias" }
)

$IsWindows = { param($Target) $Target -like "windows*" }
foreach ($T in $Targets) {
    $Ext = if (& $IsWindows $T.Target) { ".exe" } else { "" }
    $Out = Join-Path $ReleaseDir ("bias-" + $T.Target + $Ext)
    & $Lune build (Join-Path $BuildDir "bias.bundle.luau") -o $Out -t $T.Target
    if ($LASTEXITCODE -ne 0) { throw "lune build failed for $($T.Target)" }
}

# 4. Package each platform into a Rokit release zip (binary named `bias` / `bias.exe`).
foreach ($T in $Targets) {
    $Ext = if (& $IsWindows $T.Target) { ".exe" } else { "" }
    $Src = Join-Path $ReleaseDir ("bias-" + $T.Target + $Ext)
    $Staging = Join-Path $ReleaseDir ("staging-" + $T.Target)
    New-Item -ItemType Directory -Force -Path $Staging | Out-Null
    Copy-Item $Src (Join-Path $Staging $T.Exe)

    $ZipName = "bias-$Version-" + $T.Target + ".zip"
    Compress-Archive -Path (Join-Path $Staging "*") -DestinationPath (Join-Path $ReleaseDir $ZipName) -Force
    Remove-Item -Recurse -Force $Staging
    Write-Host "Packaged $ZipName"
}

Write-Host ""
Write-Host "Done. Release artifacts in: $ReleaseDir"
