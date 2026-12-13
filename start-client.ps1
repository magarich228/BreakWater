[CmdletBinding()]
param(
    [string]$GodotDirectory = 'A:\Godot\Godot_v4.8-stable'
)

$godot = Join-Path $GodotDirectory 'Godot_v4.8-stable_win64.exe'
if (-not (Test-Path -LiteralPath $godot -PathType Leaf)) {
    throw "Godot executable not found: $godot"
}

$godotArguments = @('--path', $PSScriptRoot)
& $godot @godotArguments
