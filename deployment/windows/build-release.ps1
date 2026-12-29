<#
.SYNOPSIS
    Builds and packages a versioned Windows x64 release of Medixmart Plus.

.DESCRIPTION
    Reads the semantic version and build number from medixmart_app/pubspec.yaml,
    validates any explicit -DefaultApiHost input before invoking Flutter,
    optionally runs static analysis and unit/widget tests, compiles the release
    Windows executable (MedixmartPlus.exe), packages a self-contained portable
    ZIP archive using an isolated per-run temporary staging directory, compiles
    and verifies a fresh Inno Setup installer EXE when ISCC.exe is available,
    and writes SHA256SUMS.txt into the output directory.

.PARAMETER DefaultApiHost
    Optional pharmacy server LAN IP or URL baked into the build via
    --dart-define=MEDIXMART_API_HOST (e.g., 192.168.1.100:3000 or
    https://pharmacy.medixmart.lk). When omitted, Windows builds default to
    http://127.0.0.1:3000/api and remain configurable at runtime in
    Settings -> Client Server Connection.

.PARAMETER OutputDir
    Target folder for packaged release artifacts (default: output/releases/windows).

.PARAMETER IsccPath
    Optional explicit path to Inno Setup's ISCC.exe compiler.

.PARAMETER SkipChecks
    Skip `flutter analyze --no-fatal-infos` and `flutter test` before building.

.PARAMETER SkipInstaller
    Explicitly package only the portable ZIP bundle (skipping Inno Setup).
#>
[CmdletBinding()]
param(
    [string]$DefaultApiHost = '',
    [string]$OutputDir = '',
    [string]$IsccPath = '',
    [switch]$SkipChecks,
    [switch]$SkipInstaller
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $scriptDir '..\..')).Path
. (Join-Path $repoRoot 'deployment\lib\ReleaseHelpers.ps1')

function Invoke-CheckedCommand {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )

    Write-Host ">> $FilePath $($Arguments -join ' ')" -ForegroundColor Cyan
    Push-Location $WorkingDirectory
    try {
        & $FilePath @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "Command failed with exit code ${LASTEXITCODE}: $FilePath $($Arguments -join ' ')"
        }
    }
    finally {
        Pop-Location
    }
}

$appDir = Join-Path $repoRoot 'medixmart_app'
$pubspecPath = Join-Path $appDir 'pubspec.yaml'

if (-not (Test-Path -LiteralPath $pubspecPath)) {
    throw "Could not locate pubspec.yaml at $pubspecPath"
}

$pubspecText = Get-Content -Path $pubspecPath -Raw
$versionMatch = [regex]::Match($pubspecText, '(?m)^\s*version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+([0-9]+))?')
if (-not $versionMatch.Success) {
    throw "Could not parse 'version: X.Y.Z+N' from $pubspecPath"
}

$appVersion = $versionMatch.Groups[1].Value
$buildNumber = if ($versionMatch.Groups[2].Success) { $versionMatch.Groups[2].Value } else { '1' }
$versionTag = "v$appVersion-build$buildNumber"

$validatedHost = $null
if (-not [string]::IsNullOrWhiteSpace($DefaultApiHost)) {
    $validatedHost = Resolve-ValidatedApiHost -RawHost $DefaultApiHost
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $repoRoot 'output\releases\windows'
}
elseif (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $repoRoot $OutputDir
}

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
$OutputDir = (Resolve-Path -LiteralPath $OutputDir).Path

Write-Host "============================================================" -ForegroundColor Green
Write-Host "Medixmart Plus — Windows x64 Release Packaging ($versionTag)" -ForegroundColor Green
Write-Host "Output directory : $OutputDir"
if ($null -ne $validatedHost) {
    Write-Host "Default API host : $($validatedHost.BaseUrl)"
}
else {
    Write-Host "Default API host : platform default (http://127.0.0.1:3000/api)"
}
Write-Host "============================================================" -ForegroundColor Green

if (-not $SkipChecks) {
    Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('analyze', '--no-fatal-infos') -WorkingDirectory $appDir
    Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('test') -WorkingDirectory $appDir
}

$buildArgs = @(
    'build', 'windows', '--release',
    "--dart-define=MEDIXMART_APP_VERSION=$appVersion",
    "--dart-define=MEDIXMART_BUILD_NUMBER=$buildNumber",
    '--dart-define=MEDIXMART_BUILD_CHANNEL=release'
)
if ($null -ne $validatedHost) {
    $buildArgs += "--dart-define=MEDIXMART_API_HOST=$($validatedHost.RawInput)"
}

Invoke-CheckedCommand -FilePath 'flutter' -Arguments $buildArgs -WorkingDirectory $appDir

$releaseDir = Join-Path $appDir 'build\windows\x64\runner\Release'
$exePath = Join-Path $releaseDir 'MedixmartPlus.exe'
if (-not (Test-Path -LiteralPath $exePath)) {
    throw "Expected release executable not found at $exePath"
}

$versionInfo = (Get-Item -LiteralPath $exePath).VersionInfo
Write-Host "Verified EXE metadata: Product='$($versionInfo.ProductName)', Company='$($versionInfo.CompanyName)', FileVersion='$($versionInfo.FileVersion)'" -ForegroundColor Green

$packageResult = Invoke-WindowsPackageArtifacts `
    -ReleaseDir $releaseDir `
    -OutputDir $OutputDir `
    -AppVersion $appVersion `
    -BuildNumber $buildNumber `
    -IssScriptPath (Join-Path $scriptDir 'medixmart-plus.iss') `
    -IconPath (Join-Path $appDir 'windows\runner\resources\app_icon.ico') `
    -SkipInstaller:$SkipInstaller `
    -IsccPath $IsccPath

Write-Host ""
Write-Host "Release packaging complete:" -ForegroundColor Green
foreach ($artifact in $packageResult.Artifacts) {
    $sizeMb = [math]::Round((Get-Item -LiteralPath $artifact).Length / 1MB, 2)
    Write-Host "  - $(Split-Path -Leaf $artifact) ($sizeMb MB)"
}
Write-Host "  - $(Split-Path -Leaf $packageResult.ChecksumPath)"
