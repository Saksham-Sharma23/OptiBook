# Copies the release signing key and the prod App Check token from this computer
# into the GitHub repository's encrypted secrets, for .github/workflows/release.yml.
# Run it once (and again if the key or token ever changes):
#
#   cd D:\Projects\OptiBook\app
#   .\tool\set-release-secrets.ps1
#
# Needs the GitHub CLI, signed in: `gh auth login`. Values are piped to gh, never
# printed or passed on the command line.

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw 'The GitHub CLI (gh) is not installed. Get it from https://cli.github.com, then run: gh auth login'
}
gh auth status | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Not signed in to GitHub. Run: gh auth login' }

# android/key.properties: storeFile, storePassword, keyAlias, keyPassword.
$props = @{}
foreach ($line in Get-Content 'android\key.properties') {
    if ($line -match '^\s*([^#=]+?)\s*=\s*(.*)$') { $props[$Matches[1]] = $Matches[2] }
}
foreach ($k in 'storeFile', 'storePassword', 'keyAlias', 'keyPassword') {
    if (-not $props[$k]) { throw "android\key.properties has no $k" }
}
# storeFile is relative to android\app when it isn't a full path.
$store = $props['storeFile']
if (-not [System.IO.Path]::IsPathRooted($store)) { $store = Join-Path 'android\app' $store }
if (-not (Test-Path $store)) { throw "Keystore not found: $store" }
if (-not (Test-Path 'app_check.prod.json')) { throw 'app_check.prod.json not found' }

function Set-RepoSecret([string]$name, [string]$value) {
    $value | gh secret set $name | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not set $name" }
    Write-Host "  set $name"
}

Write-Host 'Setting GitHub secrets for the release build:'
Set-RepoSecret 'RELEASE_KEYSTORE_BASE64' ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path $store))))
Set-RepoSecret 'RELEASE_STORE_PASSWORD' $props['storePassword']
Set-RepoSecret 'RELEASE_KEY_ALIAS' $props['keyAlias']
Set-RepoSecret 'RELEASE_KEY_PASSWORD' $props['keyPassword']
Set-RepoSecret 'APP_CHECK_PROD_JSON' (Get-Content 'app_check.prod.json' -Raw)
Write-Host 'Done. Push a tag like v1.0.0 to build a release.'
