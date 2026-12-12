param([string]$Godot = "godot")
$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$buildRoot = Join-Path $projectRoot "build"
$psdPython = Join-Path $buildRoot "psd-venv/Scripts/python.exe"
$suites = @(
    "adventurer_test",
    "rig_import_test",
    "run_tests",
    "part_interaction_test",
    "pixel_frames_test",
    "animation_interaction_test",
    "workspace_test"
)

if (-not (Test-Path -LiteralPath $psdPython)) { throw "Run tools/build.ps1 to prepare the PSD test environment." }
& $psdPython (Join-Path $PSScriptRoot "psd/test_import.py")
if ($LASTEXITCODE -ne 0) { throw "PSD decoder tests failed." }
foreach ($suite in $suites) {
    $log = Join-Path $buildRoot "test-$suite.log"
    $output = & $Godot --headless --path $projectRoot --script "res://tests/$suite.gd" --quit-after 5000 2>&1
    $exitCode = $LASTEXITCODE
    $output | Set-Content -LiteralPath $log
    $result = $output -match '^\w*RESULT[: ]+\s*\d+ passed, 0 failed\b'
    if ($exitCode -ne 0 -or ($output -match '^SCRIPT ERROR:|^ERROR:') -or -not $result) {
        Get-Content -LiteralPath $log -Tail 45
        throw "$suite failed. See $log"
    }
    Write-Host $result
}
