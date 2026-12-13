function Copy-BreakwaterProject {
    param([string]$SourceRoot, [string]$Destination, [ValidateSet('client', 'server')][string]$Role)
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    foreach ($file in @('project.godot', 'main.tscn', 'README.md')) {
        Copy-Item -LiteralPath (Join-Path $SourceRoot $file) -Destination $Destination
    }
    $sources = Join-Path $Destination 'src'
    New-Item -ItemType Directory -Path $sources | Out-Null
    foreach ($part in @('shared', $Role)) {
        Copy-Item -LiteralPath (Join-Path $SourceRoot "src/$part") -Destination $sources -Recurse
    }
    if ($Role -eq 'client') {
        $audio = Join-Path $Destination 'audio'
        New-Item -ItemType Directory -Path $audio | Out-Null
        Get-ChildItem -LiteralPath (Join-Path $SourceRoot 'audio') -File |
            Where-Object Extension -In '.wav', '.md' |
            Copy-Item -Destination $audio
    }
}

function Get-BreakwaterRelease {
    param([string]$Project, [string]$StateFile, [long]$Requested)
    $parts = Get-ChildItem -LiteralPath $Project -File -Recurse | Sort-Object FullName | ForEach-Object {
        $_.FullName.Substring($Project.Length + 1).Replace('\', '/') + '=' + (Get-FileHash -LiteralPath $_.FullName).Hash
    }
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        $fingerprint = [Convert]::ToBase64String($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes(($parts -join "`n"))))
    } finally { $hash.Dispose() }
    $previous = if (Test-Path -LiteralPath $StateFile) { Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json } else { @{ version = 0; fingerprint = '' } }
    if ($Requested -gt 0) {
        if ($Requested -lt [long]$previous.version -or ($Requested -eq [long]$previous.version -and $fingerprint -ne $previous.fingerprint)) {
            throw 'The release number must increase when client files change.'
        }
        $version = $Requested
    } elseif ($fingerprint -eq $previous.fingerprint) {
        $version = [long]$previous.version
    } else {
        $version = [Math]::Max([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(), [long]$previous.version + 1)
    }
    @{ version = $version; fingerprint = $fingerprint }
}
