<#
.SYNOPSIS
    Builds AirEQ Pro for iPhone Air from Windows via GitHub Actions (free macOS runner),
    downloads AirEQPro.ipa to .\dist\AirEQPro.ipa, and prepares it for Sideloadly / AltStore.

.EXAMPLE
    .\install-from-windows.ps1
    .\install-from-windows.ps1 -RepoName "AirEQPro"
#>
param(
    [string]$RepoName = "AirEQPro",
    [switch]$Private
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot

Write-Host "`n=== AirEQ Pro — Windows -> iPhone Air Installer ===" -ForegroundColor Cyan

# 1. Verify git & GitHub CLI (gh)
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "Git is not installed. Install it via: winget install Git.Git" -ForegroundColor Red
    exit 1
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "GitHub CLI (gh) is not installed." -ForegroundColor Yellow
    Write-Host "Install it in PowerShell with:" -ForegroundColor White
    Write-Host "  winget install GitHub.cli" -ForegroundColor Green
    Write-Host "Then sign in with: gh auth login`n" -ForegroundColor Green
    exit 1
}

# Check GitHub auth
$authCheck = gh auth status 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host "Please sign in to GitHub CLI first..." -ForegroundColor Yellow
    gh auth login
    if ($LASTEXITCODE -ne 0) { exit 1 }
}

# 2. Initialize git repo inside AirEQPro if needed
if (-not (Test-Path ".git")) {
    Write-Host "[1/4] Initializing local git repository..." -ForegroundColor Cyan
    git init -b main | Out-Null
    git add .
    git commit -m "Initial AirEQ Pro iOS build" | Out-Null
} else {
    Write-Host "[1/4] Staging latest changes..." -ForegroundColor Cyan
    git add .
    $status = git status --porcelain
    if ($status) {
        git commit -m "Update AirEQ Pro build" | Out-Null
    }
}

# 3. Create or push to GitHub repository
$hasOrigin = git remote 2>$null | Select-String -Pattern "^origin$"
if (-not $hasOrigin) {
    Write-Host "[2/4] Creating GitHub repo '$RepoName' and pushing..." -ForegroundColor Cyan
    $visibility = if ($Private) { "--private" } else { "--public" }
    gh repo create $RepoName $visibility --source=. --remote=origin --push
} else {
    Write-Host "[2/4] Pushing to GitHub..." -ForegroundColor Cyan
    git push -u origin main
}

# 4. Wait for macOS GitHub Actions build and download AirEQPro.ipa
Write-Host "[3/4] Waiting for GitHub Actions macOS runner to compile AirEQPro.ipa (usually 2-4 min)..." -ForegroundColor Cyan
Start-Sleep -Seconds 6

$runId = gh run list --workflow="ios-build.yml" --limit 1 --json databaseId --jq ".[0].databaseId"
if (-not $runId) {
    Write-Host "Triggering workflow manually..." -ForegroundColor Yellow
    gh workflow run ios-build.yml
    Start-Sleep -Seconds 6
    $runId = gh run list --workflow="ios-build.yml" --limit 1 --json databaseId --jq ".[0].databaseId"
}

gh run watch $runId --exit-status
if ($LASTEXITCODE -ne 0) {
    Write-Host "Cloud build failed. View logs with: gh run view $runId --log-failed" -ForegroundColor Red
    exit 1
}

$distDir = Join-Path $ProjectRoot "dist"
New-Item -ItemType Directory -Force -Path $distDir | Out-Null
Remove-Item -Path (Join-Path $distDir "AirEQPro.ipa") -ErrorAction SilentlyContinue

Write-Host "[4/4] Downloading AirEQPro.ipa into $distDir ..." -ForegroundColor Cyan
gh run download $runId --name "AirEQPro-iOS-IPA" --dir $distDir

$ipaPath = Get-ChildItem -Path $distDir -Recurse -Filter "AirEQPro.ipa" | Select-Object -First 1 -ExpandProperty FullName
if (-not $ipaPath) {
    Write-Host "Could not locate downloaded AirEQPro.ipa in $distDir" -ForegroundColor Red
    exit 1
}

Write-Host "`nSUCCESS! Built iOS package at:" -ForegroundColor Green
Write-Host "  $ipaPath" -ForegroundColor White

# 5. Launch Sideloadly or AltStore instructions
$sideloadlyPaths = @(
    "$env:LOCALAPPDATA\Sideloadly\Sideloadly.exe",
    "$env:ProgramFiles\Sideloadly\Sideloadly.exe",
    "${env:ProgramFiles(x86)}\Sideloadly\Sideloadly.exe"
)
$sideloadly = $sideloadlyPaths | Where-Object { Test-Path $_ } | Select-Object -First 1

Write-Host "`n=== Install onto your iPhone Air from Windows ===" -ForegroundColor Cyan
Write-Host "1. Plug your iPhone Air into Windows via USB-C and tap 'Trust' on the iPhone."
Write-Host "2. Open Sideloadly (https://sideloadly.io) or AltServer (https://altstore.io)."
Write-Host "3. Drag & drop this IPA file into Sideloadly, enter your Apple ID, and click Start:"
Write-Host "   $ipaPath" -ForegroundColor Yellow
Write-Host "4. On iPhone Air: Settings -> General -> VPN & Device Management -> Trust your Apple ID."
Write-Host "   (Also enable Settings -> Privacy & Security -> Developer Mode if prompted.)`n"

if ($sideloadly) {
    Write-Host "Sideloadly detected! Opening folder & launching Sideloadly..." -ForegroundColor Green
    Start-Process explorer.exe -ArgumentList "/select,`"$ipaPath`""
    Start-Process $sideloadly
} else {
    Start-Process explorer.exe -ArgumentList "/select,`"$ipaPath`""
}
