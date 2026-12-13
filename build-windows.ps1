[CmdletBinding()]
param(
    [ValidateSet('Client', 'Server', 'Both')]
    [string]$Target = 'Both',

    [string]$GodotDirectory = 'A:\Godot\Godot_v4.8-stable',

    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'dist')
)

$ErrorActionPreference = 'Stop'
$engineName = 'Godot_v4.8-stable_win64.exe'
$consoleName = 'Godot_v4.8-stable_win64_console.exe'
$engine = Join-Path $GodotDirectory $engineName
$console = Join-Path $GodotDirectory $consoleName
foreach ($binary in @($engine, $console)) {
    if (-not (Test-Path -LiteralPath $binary -PathType Leaf)) {
        throw "Godot executable not found: $binary"
    }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$output = (Resolve-Path -LiteralPath $OutputDirectory).Path
$stage = Join-Path $output ('breakwater-build-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $noticePath = Join-Path $stage 'GODOT-LICENSES.txt'
    $noticeScript = Join-Path $stage 'engine-licenses.gd'
    $licenseProject = Join-Path $stage 'license-project'
    New-Item -ItemType Directory -Path $licenseProject | Out-Null
    Set-Content -LiteralPath (Join-Path $licenseProject 'project.godot') -Value 'config_version=5' -Encoding Ascii
    @'
extends SceneTree

func _initialize() -> void:
	var output := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	if output == null:
		quit(1)
		return
	output.store_string("Godot Engine\n\n" + Engine.get_license_text())
	output.store_string("\n\nThird-party copyright notices\n\n")
	for component in Engine.get_copyright_info():
		output.store_line(component.name)
		for part in component.parts:
			for holder in part.copyright:
				output.store_line(holder)
			output.store_line("License: " + part.license)
		output.store_line("")
	var licenses := Engine.get_license_info()
	for name in licenses:
		output.store_string("\n\n" + name + "\n\n" + licenses[name])
	output.close()
	quit()
'@ | Set-Content -LiteralPath $noticeScript -Encoding Ascii
    & $console --headless --quiet --path $licenseProject --script $noticeScript --log-file (Join-Path $stage 'license.log') -- $noticePath
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $noticePath -PathType Leaf)) {
        throw 'Godot did not generate the license notices.'
    }

    $targets = if ($Target -eq 'Both') { @('Client', 'Server') } else { @($Target) }
    foreach ($package in $targets) {
        $bundle = Join-Path $stage "Breakwater-$package"
        $project = Join-Path $bundle 'game'
        $runtime = Join-Path $bundle 'engine'
        New-Item -ItemType Directory -Path $project, $runtime | Out-Null
        $projectFiles = @('project.godot', 'main.tscn', 'README.md')
        foreach ($file in $projectFiles) {
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $project
        }
        $source = Join-Path $project 'src'
        New-Item -ItemType Directory -Path $source | Out-Null
        foreach ($part in @('shared', $package.ToLowerInvariant())) {
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot "src/$part") -Destination $source -Recurse
        }
        Copy-Item -LiteralPath $noticePath -Destination $bundle
        if ($package -eq 'Client') {
            $audio = Join-Path $project 'audio'
            New-Item -ItemType Directory -Path $audio | Out-Null
            Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'audio') -File |
                Where-Object Extension -In '.wav', '.md' |
                Copy-Item -Destination $audio
            Copy-Item -LiteralPath $engine -Destination (Join-Path $runtime 'Godot.exe')
            @'
@echo off
start "" "%~dp0engine\Godot.exe" --path "%~dp0game\."
'@ | Set-Content -LiteralPath (Join-Path $bundle 'Play.cmd') -Encoding Ascii
        } else {
            Copy-Item -LiteralPath $engine, $console -Destination $runtime
            @'
@echo off
setlocal
set "PORT=%~1"
if not defined PORT set "PORT=28740"
"%~dp0engine\Godot_v4.8-stable_win64_console.exe" --headless --path "%~dp0game\." -- --server "--port=%PORT%"
'@ | Set-Content -LiteralPath (Join-Path $bundle 'Start-Server.cmd') -Encoding Ascii
        }
        $archiveName = "Breakwater-$package-Windows.zip"
        $pending = Join-Path $stage $archiveName
        $archive = Join-Path $output $archiveName
        [IO.Compression.ZipFile]::CreateFromDirectory($bundle, $pending, [IO.Compression.CompressionLevel]::Optimal, $true)
        if ([IO.File]::Exists($archive)) {
            [IO.File]::Replace($pending, $archive, [NullString]::Value)
        } else {
            [IO.File]::Move($pending, $archive)
        }
        Write-Output $archive
    }
} finally {
    $stagePath = (Resolve-Path -LiteralPath $stage).Path
    if ((Split-Path -Parent $stagePath) -eq $output -and
        (Split-Path -Leaf $stagePath) -match '^breakwater-build-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $stagePath -Recurse -Force
    }
}
