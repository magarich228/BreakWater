[CmdletBinding()]
param(
    [ValidateSet('Launch', 'Install')][string]$Mode = 'Launch',
    [string]$RequestId,
    [int]$ParentId
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$engine = Join-Path $PSScriptRoot 'Godot.exe'
$activeFile = Join-Path $PSScriptRoot 'active-game.txt'
$failureFile = Join-Path $PSScriptRoot 'update-failed.txt'

function Get-ActiveGame {
    if (Test-Path -LiteralPath $activeFile -PathType Leaf) {
        $name = [IO.File]::ReadAllText($activeFile).Trim()
        if ($name -match '^game-[0-9]{1,19}-[0-9a-f]{32}$' -and
                (Test-Path -LiteralPath (Join-Path $root "$name/project.godot") -PathType Leaf)) {
            return $name
        }
    }
    'game'
}

function Set-ActiveGame([string]$Name) {
    $pending = Join-Path $PSScriptRoot ("pointer-" + [guid]::NewGuid().ToString('N') + '.tmp')
    [IO.File]::WriteAllText($pending, $Name)
    if ([IO.File]::Exists($activeFile)) {
        [IO.File]::Replace($pending, $activeFile, [NullString]::Value)
    } else {
        [IO.File]::Move($pending, $activeFile)
    }
}

function Start-Game([string]$Name, [string]$Reconnect = '') {
    $game = Join-Path $root $Name
    $arguments = @('--path', ('"' + $game + '"'))
    if ($Reconnect) { $arguments += @('--', "--updated=$Reconnect") }
    Start-Process -FilePath $engine -ArgumentList $arguments -WorkingDirectory $root -PassThru
}

function Remove-StagedDirectory([string]$Parent, [string]$Name) {
    if ($Name -notmatch '^(game-[0-9]{1,19}-)?[0-9a-f]{32}$') { return }
    $path = Join-Path $Parent $Name
    if (Test-Path -LiteralPath $path -PathType Container) {
        $item = Get-Item -LiteralPath $path
        if (-not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
                (Split-Path -Parent $item.FullName) -eq $Parent) {
            Remove-Item -LiteralPath $item.FullName -Recurse -Force
        }
    }
}

if ($Mode -eq 'Launch') {
    Start-Game (Get-ActiveGame) | Out-Null
    exit
}
if ($RequestId -cnotmatch '^[0-9a-f]{32}$' -or $ParentId -le 0) { exit 1 }
$updates = Join-Path $root '.update'
$staged = Join-Path $updates $RequestId
$lock = $null
$previous = Get-ActiveGame
$name = ''
$pointerChanged = $false
try {
    foreach ($directory in @($updates, $staged)) {
        $item = Get-Item -LiteralPath $directory -Force
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Invalid update directory.'
        }
    }
    $lock = [IO.File]::Open((Join-Path $PSScriptRoot 'update.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::Write, [IO.FileShare]::None)
    $previous = Get-ActiveGame
    $parent = Get-Process -Id $ParentId -ErrorAction SilentlyContinue
    if ($null -ne $parent -and -not $parent.WaitForExit(15000)) { throw 'The old client did not exit.' }
    $verifyLog = Join-Path $staged 'verify.log'
    $verifierArguments = @('--headless', '--path', ('"' + $PSScriptRoot + '"'), '--script', 'res://verify-client-update.gd',
        '--log-file', ('"' + $verifyLog + '"'), '--', $RequestId)
    $verifier = Start-Process -FilePath $engine -ArgumentList $verifierArguments -WindowStyle Hidden -Wait -PassThru
    if ($verifier.ExitCode -ne 0) { throw 'Signature or package verification failed.' }
    $installed = [long][IO.File]::ReadAllText((Join-Path $root "$previous/release.version")).Trim()
    $version = [long][IO.File]::ReadAllLines((Join-Path $staged 'manifest.bin'))[1]
    if ($version -le $installed) { throw 'The update is not newer than the running installation.' }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = Join-Path $staged 'package.zip'
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        $expanded = 0L
        foreach ($entry in $zip.Entries) {
            $expanded += $entry.Length
            $relative = $entry.FullName.Replace('\', '/')
            if ($expanded -gt 268435456 -or $relative -notmatch '^(?:(?:audio|src)/[a-zA-Z0-9._/-]+/?|project\.godot|main\.tscn|README\.md|release\.version)$' -or
                    $relative.Split('/') -contains '..' -or $relative.Split('/') -contains '.') {
                throw 'Unexpected path or expanded size in the update archive.'
            }
        }
    } finally { $zip.Dispose() }
    $next = Join-Path $staged 'next'
    if (Test-Path -LiteralPath $next) { throw 'Update destination already exists.' }
    [IO.Compression.ZipFile]::ExtractToDirectory($archive, $next)
    if (-not (Test-Path -LiteralPath (Join-Path $next 'project.godot') -PathType Leaf) -or
            [long][IO.File]::ReadAllText((Join-Path $next 'release.version')).Trim() -ne $version) {
        throw 'The extracted version does not match the signed release.'
    }
    $name = "game-$version-$RequestId"
    [IO.Directory]::Move($next, (Join-Path $root $name))
    Set-ActiveGame $name
    $pointerChanged = $true
    $game = Start-Game $name $RequestId
    try {
        $deadline = [DateTime]::UtcNow.AddSeconds(22)
        $ready = Join-Path $staged 'started.ok'
        while (-not $game.HasExited -and -not (Test-Path -LiteralPath $ready) -and [DateTime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 150
        }
        if ($game.HasExited -or -not (Test-Path -LiteralPath $ready)) {
            if (-not $game.HasExited) { $game.Kill(); $game.WaitForExit() }
            throw 'The updated client did not reach the lobby.'
        }
    } finally { $game.Dispose() }
    foreach ($old in (Get-ChildItem -LiteralPath $root -Directory -Filter 'game-*')) {
        if ($old.Name -ne $name -and $old.Name -ne $previous -and $old.Name -match '^game-[0-9]{1,19}-[0-9a-f]{32}$') {
            try { Remove-StagedDirectory $root $old.Name } catch { Write-Warning $_.Exception.Message }
        }
    }
} catch {
    if ($null -eq $lock) { exit 1 }
    $failure = $_.Exception.Message
    if ($pointerChanged) { Set-ActiveGame $previous }
    if ($name) {
        try { Remove-StagedDirectory $root $name } catch { Write-Warning $_.Exception.Message }
    }
    try { [IO.File]::WriteAllText($failureFile, $failure) } catch { Write-Warning $_.Exception.Message }
    Start-Game $previous | Out-Null
    exit 1
} finally {
    if ($null -ne $lock) { $lock.Dispose() }
    if ($updates -and (Test-Path -LiteralPath $updates -PathType Container) -and
            -not ((Get-Item -LiteralPath $updates -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        try { Remove-StagedDirectory $updates $RequestId } catch { Write-Warning $_.Exception.Message }
    }
}
