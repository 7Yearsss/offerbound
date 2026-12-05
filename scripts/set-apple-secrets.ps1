# Puts the App Store Connect API key and team details into this repo's GitHub Actions secrets,
# so the "testflight" job in .github/workflows/ios.yml can sign and upload. Run it yourself:
#   pwsh scripts/set-apple-secrets.ps1
# The same key and team as watch-buddy work here; only the bundle ID differs.
# Values go straight from this prompt to GitHub (gh secret set); nothing is written to disk or the repo.
$ErrorActionPreference = 'Stop'
$repo = '7Yearsss/offerbound'

gh auth status *> $null
if ($LASTEXITCODE -ne 0) { throw 'Run "gh auth login" first.' }

# Offer the keys already downloaded for watch-buddy, so there's nothing to hunt for.
$found = @(Get-ChildItem -Path (Join-Path $PSScriptRoot '..\..\watch-buddy') -Filter 'AuthKey_*.p8' -ErrorAction SilentlyContinue)
for ($i = 0; $i -lt $found.Count; $i++) { Write-Host "  [$($i + 1)] $($found[$i].FullName)" }
$answer = (Read-Host 'Path to the AuthKey_XXXXXXXXXX.p8 file (or a number above)').Trim('"', ' ')
$p8 = if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $found.Count) { $found[[int]$answer - 1].FullName } else { $answer }
if (-not (Test-Path $p8)) { throw "Not found: $p8" }

# The Key ID is in the file name (AuthKey_<KeyID>.p8); confirm or type it.
$guess = if ((Split-Path $p8 -Leaf) -match '^AuthKey_([A-Z0-9]{10})\.p8$') { $Matches[1] } else { '' }
$keyId = Read-Host "Key ID [$guess]"
if (-not $keyId) { $keyId = $guess }
$issuer = Read-Host 'Issuer ID (UUID shown above the keys list in App Store Connect)'
$team = Read-Host 'Team ID (10 characters, developer.apple.com → Membership)'
$bundle = Read-Host 'Bundle ID registered for Offerbound (e.g. com.yourname.offerbound)'

if ($keyId -notmatch '^[A-Z0-9]{10}$') { throw "Key ID looks wrong: $keyId" }
if ($issuer -notmatch '^[0-9a-fA-F-]{36}$') { throw "Issuer ID looks wrong: $issuer" }
if ($team -notmatch '^[A-Z0-9]{10}$') { throw "Team ID looks wrong: $team" }
if ($bundle -notmatch '^[A-Za-z0-9.-]+$') { throw "Bundle ID looks wrong: $bundle" }

$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path $p8)))

function Set-RepoSecret($name, $value) {
    $value | gh secret set $name --repo $repo
    if ($LASTEXITCODE -ne 0) { throw "Failed to set $name" }
    Write-Host "  set $name"
}
Set-RepoSecret ASC_KEY_ID $keyId
Set-RepoSecret ASC_ISSUER_ID $issuer
Set-RepoSecret ASC_KEY_P8_BASE64 $b64
Set-RepoSecret APPLE_TEAM_ID $team
Set-RepoSecret OFFERBOUND_BUNDLE_ID $bundle

Write-Host "`nDone."
gh secret list --repo $repo

$go = Read-Host "`nStart a TestFlight build now? [Y/n]"
if ($go -notmatch '^[nN]') {
    gh workflow run ios.yml --repo $repo --ref build/mvp -f testflight=true
    Write-Host 'Started: https://github.com/7Yearsss/offerbound/actions/workflows/ios.yml'
}
