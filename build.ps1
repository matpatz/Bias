#!/usr/bin/env pwsh
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$apps = @("voltex", "envlogger", "renamer", "25ms")

foreach ($app in $apps) {
    $projectDir = Join-Path $root "Programs\$app"
    $outDir = Join-Path $root "Programs\bin\$app"

    Write-Host "Building $app..." -ForegroundColor Cyan
    dotnet publish (Join-Path $projectDir "$app.csproj") -c Release -o $outDir

    if ($LASTEXITCODE -ne 0) {
        Write-Host "Build failed for $app!" -ForegroundColor Red
        exit 1
    }

    # Keep the source folder pristine: drop intermediate build output.
    Remove-Item -Recurse -Force (Join-Path $projectDir "bin") -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force (Join-Path $projectDir "obj") -ErrorAction SilentlyContinue

    $exePath = Join-Path $outDir "$app.exe"
    if (Test-Path $exePath) {
        Write-Host "Built: $exePath" -ForegroundColor Green
    } else {
        Write-Host "Build succeeded but $app.exe not found!" -ForegroundColor Red
        exit 1
    }
}


