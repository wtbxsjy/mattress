<#
.SYNOPSIS
    Regenerate inventory/apps.json and inventory/README.md from this machine's Scoop installation.

.DESCRIPTION
    Reads `scoop export` (installed apps and buckets), resolves which version the
    official/community buckets currently offer for every app, and flags the apps that are
    tracked by this repository's own bucket/ folder. Run it after installing or updating
    apps so the inventory does not drift.

.EXAMPLE
    pwsh -File scripts/update-inventory.ps1

.EXAMPLE
    pwsh -File scripts/update-inventory.ps1 -ScoopRoot D:\scoop -OutDir .\inventory
#>
[CmdletBinding()]
param(
    [string] $ScoopRoot,
    [string] $OutDir,
    # Buckets treated as "official" for this repo: never mirrored into bucket/.
    [string[]] $OfficialBucket = @(
        'main', 'extras', 'versions', 'nerd-fonts', 'nonportable',
        'java', 'games', 'dorado', 'nirsoft-alternative', 'wsl'
    )
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $ScoopRoot) {
    $ScoopRoot = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $HOME 'scoop' }
}
if (-not $OutDir) { $OutDir = Join-Path $repoRoot 'inventory' }
if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) {
    throw "scoop was not found on PATH. 'scoop export' is required to build the inventory."
}

Write-Host "scoop root : $ScoopRoot"
Write-Host "output dir : $OutDir"

$export = (scoop export 2>$null | Out-String) | ConvertFrom-Json
if (-not $export.apps) { throw "'scoop export' returned no apps." }

$manifestCache = @{}
function Get-ManifestVersion([string] $Path) {
    if (-not $manifestCache.ContainsKey($Path)) {
        $manifestCache[$Path] = if (Test-Path -LiteralPath $Path) {
            (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json).version
        } else { $null }
    }
    $manifestCache[$Path]
}

$apps = foreach ($app in $export.apps) {
    $hitBucket = $null
    $hitVersion = $null
    foreach ($bucket in $OfficialBucket) {
        $version = Get-ManifestVersion (Join-Path (Join-Path (Join-Path $ScoopRoot 'buckets') $bucket) "bucket\$($app.Name).json")
        if ($version) {
            $hitBucket = $bucket
            $hitVersion = $version
            break
        }
    }

    $trackedVersion = Get-ManifestVersion (Join-Path $repoRoot "bucket\$($app.Name).json")
    # "nightly" / "latest" style versions are channels, not comparable version numbers.
    $outdated = [bool] ($hitVersion -and $hitVersion -ne $app.Version -and $hitVersion -match '^\d')

    [pscustomobject][ordered]@{
        name             = $app.Name
        version          = $app.Version
        source           = $app.Source
        source_kind      = if ($OfficialBucket -contains $app.Source) { 'official' } else { 'third-party' }
        tracked_here     = [bool] $trackedVersion
        tracked_version  = $trackedVersion
        official_bucket  = $hitBucket
        official_version = $hitVersion
        outdated         = $outdated
        updated          = $app.Updated
    }
}

$apps = @($apps | Sort-Object source, name)
$drift = @($apps | Where-Object { $_.outdated })
$tracked = @($apps | Where-Object { $_.tracked_here })

$trackedManifests = @(foreach ($file in Get-ChildItem (Join-Path $repoRoot 'bucket') -Filter '*.json') {
    $manifest = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
    $installed = $apps | Where-Object { $_.name -ceq $file.BaseName } | Select-Object -First 1
    $alsoIn = $null
    foreach ($bucket in $OfficialBucket) {
        if (Get-ManifestVersion (Join-Path (Join-Path (Join-Path $ScoopRoot 'buckets') $bucket) "bucket\$($file.BaseName).json")) {
            $alsoIn = $bucket
            break
        }
    }
    [pscustomobject][ordered]@{
        name              = $file.BaseName
        manifest_version  = $manifest.version
        also_in           = $alsoIn
        installed         = [bool] $installed
        installed_version = if ($installed) { $installed.version } else { $null }
        needs_update      = [bool] ($installed -and $installed.version -ne $manifest.version)
    }
}) | Sort-Object name

$doc = [ordered]@{
    generator    = 'scripts/update-inventory.ps1'
    generated_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    machine      = $env:USERNAME
    scoop_root   = $ScoopRoot
    counts       = [ordered]@{
        apps              = $apps.Count
        tracked           = $tracked.Count
        tracked_manifests = $trackedManifests.Count
        drift             = $drift.Count
        third_party       = @($apps | Where-Object { $_.source_kind -eq 'third-party' }).Count
    }
    official_buckets    = $OfficialBucket
    buckets             = @($export.buckets | ForEach-Object {
        [ordered]@{ name = $_.Name; source = $_.Source; manifests = $_.Manifests; updated = $_.Updated }
    })
    tracked_manifests   = $trackedManifests
    apps                = $apps
}

if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir | Out-Null }
$jsonPath = Join-Path $OutDir 'apps.json'
$doc | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $jsonPath -Encoding utf8

# --- inventory/README.md ---------------------------------------------------
$md = [System.Text.StringBuilder]::new()
[void]$md.AppendLine('# Local Scoop inventory')
[void]$md.AppendLine('')
[void]$md.AppendLine('> Generated by [`scripts/update-inventory.ps1`](../scripts/update-inventory.ps1). **Do not edit by hand** — re-run the script instead.')
[void]$md.AppendLine('')
[void]$md.AppendLine("Snapshot of the Scoop apps installed on **$($env:USERNAME)**, root ``$ScoopRoot``, taken **$($doc.generated_at)**.")
[void]$md.AppendLine('')
[void]$md.AppendLine("**$($apps.Count)** apps installed, **$($trackedManifests.Count)** manifests in this bucket, **$($tracked.Count)** installed apps tracked here, **$($drift.Count)** behind the version their bucket offers, **$($doc.counts.third_party)** installed from a third-party bucket.")
[void]$md.AppendLine('')
[void]$md.AppendLine('## Apps')
[void]$md.AppendLine('')
[void]$md.AppendLine('`Tracked here` means `bucket/<name>.json` exists in this repository. The bucket only mirrors apps that no official/community bucket ships (see [tracked manifests](#tracked-by-this-bucket)); everything else is installed from its own bucket and just recorded in this list.')
$duplicates = @($trackedManifests | Where-Object { $_.also_in })
if ($duplicates.Count -gt 0) {
    [void]$md.AppendLine('')
    [void]$md.AppendLine("Legacy duplicate manifests still shadowed by their original bucket: $(($duplicates | ForEach-Object { "``$($_.name)`` ($($_.also_in))" }) -join ', ').")
}
[void]$md.AppendLine('')
[void]$md.AppendLine('| App | Installed | Source | Tracked here | Offered by bucket |')
[void]$md.AppendLine('| --- | --- | --- | --- | --- |')
foreach ($app in $apps) {
    $trackedCell = if ($app.tracked_here) { "yes ($($app.tracked_version))" } else { '' }
    $offeredCell = if ($app.official_bucket) { "$($app.official_bucket) $($app.official_version)" } else { '—' }
    if ($app.outdated) { $offeredCell = "$offeredCell (newer)" }
    [void]$md.AppendLine("| $($app.name) | $($app.version) | $($app.source) | $trackedCell | $offeredCell |")
}

[void]$md.AppendLine('')
[void]$md.AppendLine('## Tracked by this bucket')
[void]$md.AppendLine('')
[void]$md.AppendLine('| Manifest | Bucket version | Also in bucket | Installed | Local version | Action |')
[void]$md.AppendLine('| --- | --- | --- | --- | --- | --- |')
foreach ($t in $trackedManifests) {
    $installedCell = if ($t.installed) { 'yes' } else { 'no' }
    $localCell = if ($t.installed_version) { $t.installed_version } else { '—' }
    $alsoCell = if ($t.also_in) { $t.also_in } else { '—' }
    $actionCell = if (-not $t.installed) { 'not installed' } elseif (-not $t.needs_update) { 'up to date' } else { 'version differs' }
    [void]$md.AppendLine("| $($t.name) | $($t.manifest_version) | $alsoCell | $installedCell | $localCell | $actionCell |")
}

[void]$md.AppendLine('')
[void]$md.AppendLine('## Buckets')
[void]$md.AppendLine('')
[void]$md.AppendLine('| Bucket | Manifests | Source |')
[void]$md.AppendLine('| --- | --- | --- |')
foreach ($bucket in $export.buckets) {
    [void]$md.AppendLine("| $($bucket.Name) | $($bucket.Manifests) | $($bucket.Source) |")
}

[void]$md.AppendLine('')
[void]$md.AppendLine('## Restore on a fresh machine')
[void]$md.AppendLine('')
[void]$md.AppendLine('```pwsh')
$usedBuckets = @($apps | ForEach-Object { $_.source } | Sort-Object -Unique)
foreach ($bucket in $export.buckets | Where-Object { $_.Name -ne 'main' -and $usedBuckets -contains $_.Name }) {
    [void]$md.AppendLine("scoop bucket add $($bucket.Name) $($bucket.Source)")
}
[void]$md.AppendLine('scoop bucket add mattress https://github.com/wtbxsjy/mattress')
[void]$md.AppendLine('')
[void]$md.AppendLine('$apps = @(')
$appNames = @($apps | ForEach-Object { "    '$($_.name)'" })
for ($i = 0; $i -lt $appNames.Count; $i++) {
    $suffix = if ($i -lt $appNames.Count - 1) { ',' } else { '' }
    [void]$md.AppendLine($appNames[$i] + $suffix)
}
[void]$md.AppendLine(')')
[void]$md.AppendLine('scoop install @apps')
[void]$md.AppendLine('```')
[void]$md.AppendLine('')
[void]$md.AppendLine('`main` is built into Scoop. Re-run `pwsh -File scripts/update-inventory.ps1` after `scoop install` / `scoop uninstall` and commit the diff.')

$mdPath = Join-Path $OutDir 'README.md'
$md.ToString() | Set-Content -LiteralPath $mdPath -Encoding utf8

Write-Host "wrote $jsonPath"
Write-Host "wrote $mdPath"
Write-Host "apps=$($apps.Count) tracked=$($tracked.Count) manifests=$($trackedManifests.Count) drift=$($drift.Count)"
