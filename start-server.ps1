[CmdletBinding()]
param(
    [ValidateRange(1024, 65535)]
    [int]$Port = 28740,

    [string]$GodotDirectory = 'A:\Godot\Godot_v4.8-stable'
)

$godot = Join-Path $GodotDirectory 'Godot_v4.8-stable_win64_console.exe'
if (-not (Test-Path -LiteralPath $godot -PathType Leaf)) {
    throw "Godot console executable not found: $godot"
}

$godotArguments = @('--headless', '--path', $PSScriptRoot, '--', '--server', "--port=$Port")
& $godot @godotArguments
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
