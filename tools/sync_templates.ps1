$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$files = @("core/character.gd", "core/art_mesh.gd", "core/accessory_glue.gd", "core/input_router.gd", "core/action_player.gd", "services/project_store.gd", "runtime/shared/character_view.gd", "runtime/shared/pixel_effects.gd", "runtime/shared/secondary_motion.gd", "runtime/game/controller.gd", "runtime/game/character.tscn", "runtime/game/world.gd", "runtime/game/world.tscn")
foreach ($relative in $files) {
    $destination = Join-Path $projectRoot "exporters/templates/$relative.txt"
    New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $projectRoot $relative) -Destination $destination
}
