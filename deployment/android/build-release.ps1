<#
.SYNOPSIS
    Builds and packages a signed Android release APK of Medixmart Plus.

.DESCRIPTION
    Reads the semantic version and build number from medixmart_app/pubspec.yaml,
    requires and strictly validates a non-emulator/non-loopback -DefaultApiHost
    for production APKs, scopes Android cleartext HTTP traffic strictly to that
    single approved pharmacy host (or keeps HTTPS-only when using https://),
    validates medixmart_app/android/key.properties and its referenced release
    keystore, optionally runs flutter analyze and flutter test, builds the
    release APK, copies the versioned APK into output/releases/android, and
    writes SHA256SUMS.txt.

.PARAMETER DefaultApiHost
    Required for production Android releases. Pharmacy server HTTPS URL or LAN
    IP:port baked into the APK via --dart-define=MEDIXMART_API_HOST (e.g.,
    https://pharmacy.medixmart.lk or 192.168.1.100:3000). Rejects emulator and
    loopback addresses (10.0.2.2, 127.0.0.1, localhost) for production APKs.

.PARAMETER OutputDir
    Target folder for packaged APK artifacts (default: output/releases/android).

.PARAMETER SkipChecks
    Skip `flutter analyze --no-fatal-infos` and `flutter test` before building.

.PARAMETER AllowDebugSigningForSmokeTest
    Explicitly opt into debug signing for local non-production build verification
    when android/key.properties is not yet configured. Outputs a clearly labeled
    `-debug-signed-smoke.apk` filename so it cannot be mistaken for a release APK.
#>
[CmdletBinding()]
param(
    [string]$DefaultApiHost = '',
    [string]$OutputDir = '',
    [switch]$SkipChecks,
    [switch]$AllowDebugSigningForSmokeTest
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
$androidDir = Join-Path $appDir 'android'
$pubspecPath = Join-Path $appDir 'pubspec.yaml'
$keyPropsPath = Join-Path $androidDir 'key.properties'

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

# Validate DefaultApiHost BEFORE invoking Flutter or Gradle
$validatedHost = $null
if ([string]::IsNullOrWhiteSpace($DefaultApiHost)) {
    if (-not $AllowDebugSigningForSmokeTest) {
        throw "DefaultApiHost is required for production Android APKs so tablets never target the Android emulator address (10.0.2.2). Pass -DefaultApiHost <https://pharmacy.medixmart.lk | 192.168.1.100:3000>."
    }
    Write-Warning "No -DefaultApiHost provided for smoke build; the APK will prompt for first-run server setup before login (HTTPS-only)."
}
else {
    $validatedHost = Resolve-ValidatedApiHost `
        -RawHost $DefaultApiHost `
        -DisallowEmulatorAndLoopback:(-not $AllowDebugSigningForSmokeTest)
}

# Validate private signing configuration before invoking Flutter/Gradle
$hasValidKeystore = $false
if (Test-Path -LiteralPath $keyPropsPath) {
    $props = @{}
    foreach ($line in Get-Content -Path $keyPropsPath) {
        $trimmed = $line.Trim()
        if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }
        $idx = $trimmed.IndexOf('=')
        if ($idx -gt 0) {
            $k = $trimmed.Substring(0, $idx).Trim()
            $v = $trimmed.Substring($idx + 1).Trim()
            $props[$k] = $v
        }
    }

    $requiredKeys = @('storeFile', 'storePassword', 'keyAlias', 'keyPassword')
    $missingKeys = @($requiredKeys | Where-Object { -not $props.ContainsKey($_) -or [string]::IsNullOrWhiteSpace($props[$_]) })

    if ($missingKeys.Count -eq 0) {
        $storeFileRaw = $props['storeFile']
        $resolvedStore = if ([System.IO.Path]::IsPathRooted($storeFileRaw)) {
            $storeFileRaw
        }
        else {
            Join-Path $androidDir $storeFileRaw
        }
        if (Test-Path -LiteralPath $resolvedStore) {
            $hasValidKeystore = $true
            Write-Host "Verified release signing config: $keyPropsPath -> $resolvedStore" -ForegroundColor Green
        }
        else {
            Write-Warning "key.properties references a keystore that does not exist: $resolvedStore"
        }
    }
    else {
        Write-Warning "key.properties is missing required keys: $($missingKeys -join ', ')"
    }
}

if (-not $hasValidKeystore -and -not $AllowDebugSigningForSmokeTest) {
    Write-Host ""
    Write-Host "ERROR: Android release signing is not configured." -ForegroundColor Red
    Write-Host "Create a private release keystore outside this repository and configure:" -ForegroundColor Yellow
    Write-Host "  $keyPropsPath" -ForegroundColor Yellow
    Write-Host "See deployment\android\README.md for exact keytool and key.properties instructions." -ForegroundColor Yellow
    Write-Host "(For local non-production smoke tests only, pass -AllowDebugSigningForSmokeTest.)" -ForegroundColor DarkGray
    exit 1
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $repoRoot 'output\releases\android'
}
elseif (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $repoRoot $OutputDir
}

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
$OutputDir = (Resolve-Path -LiteralPath $OutputDir).Path

$signingLabel = if ($hasValidKeystore) { 'release keystore' } else { 'DEBUG-SIGNED SMOKE TEST (NOT FOR PRODUCTION)' }
$channel = if ($hasValidKeystore) { 'release' } else { 'smoke' }
$approvedCleartextHost = if ($null -ne $validatedHost) { $validatedHost.ApprovedCleartextHost } else { '' }
$transportPolicyLabel = if ($approvedCleartextHost -ne '') {
    "HTTPS default + HTTP exception scoped ONLY to $approvedCleartextHost"
}
else {
    'HTTPS only (cleartext HTTP disabled)'
}

Write-Host "============================================================" -ForegroundColor Green
Write-Host "Medixmart Plus — Android Release APK Packaging ($versionTag)" -ForegroundColor Green
Write-Host "Application ID   : lk.medixmart.plus"
Write-Host "Signing mode     : $signingLabel"
Write-Host "Output directory : $OutputDir"
if ($null -ne $validatedHost) {
    Write-Host "Default API host : $($validatedHost.BaseUrl)"
}
else {
    Write-Host "Default API host : first-run setup required before login"
}
Write-Host "Transport policy : $transportPolicyLabel"
Write-Host "============================================================" -ForegroundColor Green

if (-not $SkipChecks) {
    Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('analyze', '--no-fatal-infos') -WorkingDirectory $appDir
    Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('test') -WorkingDirectory $appDir
}

$buildArgs = @(
    'build', 'apk', '--release',
    "--dart-define=MEDIXMART_APP_VERSION=$appVersion",
    "--dart-define=MEDIXMART_BUILD_NUMBER=$buildNumber",
    "--dart-define=MEDIXMART_BUILD_CHANNEL=$channel"
)
if ($null -ne $validatedHost) {
    $buildArgs += "--dart-define=MEDIXMART_API_HOST=$($validatedHost.RawInput)"
}
if ($approvedCleartextHost -ne '') {
    $buildArgs += "--dart-define=MEDIXMART_APPROVED_HTTP_HOST=$approvedCleartextHost"
}

$previousGradleSigningFlag = $env:ORG_GRADLE_PROJECT_allowUnsignedDebugSigning
$previousGradleCleartextHost = $env:ORG_GRADLE_PROJECT_approvedCleartextHost
try {
    if (-not $hasValidKeystore -and $AllowDebugSigningForSmokeTest) {
        Write-Warning "Building with debug signing for local smoke test ONLY. Do NOT distribute to pharmacy devices."
        $env:ORG_GRADLE_PROJECT_allowUnsignedDebugSigning = 'true'
    }
    else {
        Remove-Item Env:ORG_GRADLE_PROJECT_allowUnsignedDebugSigning -ErrorAction SilentlyContinue
    }

    if ($approvedCleartextHost -ne '') {
        $env:ORG_GRADLE_PROJECT_approvedCleartextHost = $approvedCleartextHost
    }
    else {
        Remove-Item Env:ORG_GRADLE_PROJECT_approvedCleartextHost -ErrorAction SilentlyContinue
    }

    Invoke-CheckedCommand -FilePath 'flutter' -Arguments $buildArgs -WorkingDirectory $appDir
}
finally {
    if ($null -eq $previousGradleSigningFlag) {
        Remove-Item Env:ORG_GRADLE_PROJECT_allowUnsignedDebugSigning -ErrorAction SilentlyContinue
    }
    else {
        $env:ORG_GRADLE_PROJECT_allowUnsignedDebugSigning = $previousGradleSigningFlag
    }

    if ($null -eq $previousGradleCleartextHost) {
        Remove-Item Env:ORG_GRADLE_PROJECT_approvedCleartextHost -ErrorAction SilentlyContinue
    }
    else {
        $env:ORG_GRADLE_PROJECT_approvedCleartextHost = $previousGradleCleartextHost
    }
}

$sourceApk = Join-Path $appDir 'build\app\outputs\flutter-apk\app-release.apk'
if (-not (Test-Path -LiteralPath $sourceApk)) {
    throw "Expected release APK not found at $sourceApk"
}

$apkFileName = if ($hasValidKeystore) {
    "MedixmartPlus-$versionTag-android-release.apk"
}
else {
    "MedixmartPlus-$versionTag-android-debug-signed-smoke.apk"
}
$destApk = Join-Path $OutputDir $apkFileName
Copy-Item -Path $sourceApk -Destination $destApk -Force

$checksumName = if ($hasValidKeystore) {
    "SHA256SUMS-$versionTag.txt"
}
else {
    "SHA256SUMS-$versionTag-smoke.txt"
}
$checksumPath = Join-Path $OutputDir $checksumName
$hash = (Get-FileHash -LiteralPath $destApk -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -Path $checksumPath -Value "$hash  $apkFileName" -Encoding ASCII

$sizeMb = [math]::Round((Get-Item -LiteralPath $destApk).Length / 1MB, 2)
Write-Host ""
Write-Host "Android APK packaging complete:" -ForegroundColor Green
Write-Host "  - $apkFileName ($sizeMb MB)"
Write-Host "  - $checksumName"
