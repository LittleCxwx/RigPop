$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$files = Get-Content -LiteralPath (Join-Path $projectRoot "exporters/runtime_sources.json") -Raw | ConvertFrom-Json
if (-not $files -or $files.Count -eq 0) { throw "Godot runtime manifest is empty." }
foreach ($relative in $files) {
    $destination = Join-Path $projectRoot "exporters/generated/$relative.txt"
    New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $projectRoot $relative) -Destination $destination
}
