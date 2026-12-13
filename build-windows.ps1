[CmdletBinding()]
param(
    [ValidateSet('Client', 'Server', 'Both')]
    [string]$Target = 'Both',

    [string]$GodotDirectory = 'A:\Godot\Godot_v4.8-stable',

    [string]$OutputDirectory,

    [string]$SigningDirectory,

    [ValidateRange(0, 9223372036854775807)]
    [long]$ReleaseVersion = 0
)

$ErrorActionPreference = 'Stop'
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $PSScriptRoot 'dist' }
if (-not $SigningDirectory) { $SigningDirectory = Join-Path $PSScriptRoot 'dist/update-signing' }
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
. (Join-Path $PSScriptRoot 'tools/windows-release.ps1')
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
New-Item -ItemType Directory -Force -Path $SigningDirectory | Out-Null
$signing = (Resolve-Path -LiteralPath $SigningDirectory).Path
$output = (Resolve-Path -LiteralPath $OutputDirectory).Path
$stage = Join-Path $output ('breakwater-build-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
$releaseLock = $null
try {
    $releaseLock = [IO.File]::Open((Join-Path $signing 'build.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::Write, [IO.FileShare]::None)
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

    $clientProject = Join-Path $stage 'client-project'
    Copy-BreakwaterProject $PSScriptRoot $clientProject 'client'
    $statePath = Join-Path $signing 'release.json'
    if ((Test-Path -LiteralPath $statePath -PathType Leaf) -and -not (Test-Path -LiteralPath (Join-Path $signing 'publisher-private.pem') -PathType Leaf)) {
        throw 'The signing key for existing client releases is missing.'
    }
    $release = Get-BreakwaterRelease -Project $clientProject -StateFile $statePath -Requested $ReleaseVersion
    Set-Content -LiteralPath (Join-Path $clientProject 'release.version') -Value $release.version -Encoding Ascii
    $metadata = Join-Path $stage 'update-release'
    New-Item -ItemType Directory -Path $metadata | Out-Null
    $payload = Join-Path $metadata 'client.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($clientProject, $payload, [IO.Compression.CompressionLevel]::Optimal, $false)
    & $console --headless --quiet --path $PSScriptRoot --script (Join-Path $PSScriptRoot 'tools/sign-client-update.gd') --log-file (Join-Path $stage 'sign.log') -- $signing $payload $metadata $release.version
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $metadata 'manifest.sig') -PathType Leaf)) {
        throw 'Could not sign the Windows client release.'
    }
    $newState = Join-Path $signing ('release-' + [guid]::NewGuid().ToString('N') + '.tmp')
    $release | ConvertTo-Json -Compress | Set-Content -LiteralPath $newState -Encoding Ascii
    if ([IO.File]::Exists($statePath)) { [IO.File]::Replace($newState, $statePath, [NullString]::Value) }
    else { [IO.File]::Move($newState, $statePath) }

    $targets = if ($Target -eq 'Both') { @('Client', 'Server') } else { @($Target) }
    foreach ($package in $targets) {
        $bundle = Join-Path $stage "Breakwater-$package"
        $project = Join-Path $bundle 'game'
        $runtime = Join-Path $bundle 'engine'
        New-Item -ItemType Directory -Path $runtime | Out-Null
        Copy-Item -LiteralPath $noticePath -Destination $bundle
        if ($package -eq 'Client') {
            Copy-Item -LiteralPath $clientProject -Destination $project -Recurse
            Copy-Item -LiteralPath $engine -Destination (Join-Path $runtime 'Godot.exe')
            Copy-Item -LiteralPath (Join-Path $metadata 'update-public.pem'),
                (Join-Path $PSScriptRoot 'tools/client-update.ps1'),
                (Join-Path $PSScriptRoot 'tools/verify-client-update.gd'),
                (Join-Path $PSScriptRoot 'src/shared/update_manifest.gd') -Destination $runtime
            Set-Content -LiteralPath (Join-Path $runtime 'project.godot') -Value 'config_version=5' -Encoding Ascii
            @'
@echo off
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0engine\client-update.ps1"
'@ | Set-Content -LiteralPath (Join-Path $bundle 'Play.cmd') -Encoding Ascii
        } else {
            Copy-BreakwaterProject $PSScriptRoot $project 'server'
            $updates = Join-Path $bundle 'updates'
            New-Item -ItemType Directory -Path $updates | Out-Null
            Copy-Item -LiteralPath $payload, (Join-Path $metadata 'manifest.bin'), (Join-Path $metadata 'manifest.sig') -Destination $updates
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
    if ($null -ne $releaseLock) { $releaseLock.Dispose() }
    $stagePath = (Resolve-Path -LiteralPath $stage).Path
    if ((Split-Path -Parent $stagePath) -eq $output -and
        (Split-Path -Leaf $stagePath) -match '^breakwater-build-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $stagePath -Recurse -Force
    }
}
