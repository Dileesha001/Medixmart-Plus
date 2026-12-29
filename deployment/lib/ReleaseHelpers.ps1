<#
.SYNOPSIS
    Shared PowerShell 5.1 release validation and packaging helpers for
    Medixmart Plus Windows and Android release scripts.
#>

Set-StrictMode -Version Latest

function Test-ValidHostLiteral {
    param([Parameter(Mandatory = $true)][string]$HostName)

    if ([string]::IsNullOrWhiteSpace($HostName) -or $HostName.Length -gt 253) {
        return $false
    }

    if ($HostName -match '^[0-9.]+$') {
        $parts = $HostName.Split('.')
        if ($parts.Length -ne 4) {
            return $false
        }
        foreach ($part in $parts) {
            if ($part.Length -eq 0 -or $part.Length -gt 3) {
                return $false
            }
            $octet = 0
            if (-not [int]::TryParse($part, [ref]$octet) -or $octet -lt 0 -or $octet -gt 255) {
                return $false
            }
        }
        return $true
    }

    return ($HostName -match '^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$')
}

function Test-IsIpv4Loopback {
    param([Parameter(Mandatory = $true)][string]$HostName)

    if ($HostName -notmatch '^[0-9.]+$') {
        return $false
    }

    $parts = $HostName.Split('.')
    if ($parts.Length -ne 4) {
        return $false
    }

    $firstOctet = -1
    for ($i = 0; $i -lt 4; $i++) {
        if ($parts[$i].Length -eq 0 -or $parts[$i].Length -gt 3) {
            return $false
        }
        $octet = 0
        if (-not [int]::TryParse($parts[$i], [ref]$octet) -or $octet -lt 0 -or $octet -gt 255) {
            return $false
        }
        if ($i -eq 0) {
            $firstOctet = $octet
        }
    }

    return ($firstOctet -eq 127)
}

function Resolve-ValidatedApiHost {
    <#
    .SYNOPSIS
        Strictly validates an explicit -DefaultApiHost value before invoking Flutter.
        Rejects whitespace, unsupported schemes, empty hosts, invalid ports,
        malformed IPv4 literals/hostnames, and (when -DisallowEmulatorAndLoopback
        is set) Android emulator/loopback addresses.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$RawHost,
        [switch]$DisallowEmulatorAndLoopback,
        [int]$DefaultPort = 3000
    )

    $trimmed = $RawHost.Trim()
    if ([string]::IsNullOrEmpty($trimmed)) {
        throw "DefaultApiHost cannot be empty. Provide a valid pharmacy server address (e.g., https://pharmacy.medixmart.lk or 192.168.1.100:3000)."
    }

    if ($trimmed -match '\s') {
        throw "Invalid DefaultApiHost '$RawHost': server address cannot contain whitespace."
    }

    if ($trimmed.Contains('@') -or $trimmed.Contains('?') -or $trimmed.Contains('#')) {
        throw "Invalid DefaultApiHost '$RawHost': provide only scheme, host, optional port, and optional /api path (no credentials, query, or fragment)."
    }

    $hasExplicitScheme = $trimmed.Contains('://')
    if ($hasExplicitScheme -and -not ($trimmed.StartsWith('http://') -or $trimmed.StartsWith('https://'))) {
        throw "Invalid DefaultApiHost '$RawHost': unsupported scheme. Only http:// and https:// are supported."
    }

    $scheme = 'http'
    $rest = $trimmed
    if ($hasExplicitScheme) {
        $schemeIdx = $trimmed.IndexOf('://')
        $scheme = $trimmed.Substring(0, $schemeIdx).ToLowerInvariant()
        $rest = $trimmed.Substring($schemeIdx + 3)
    }

    if ([string]::IsNullOrEmpty($rest) -or $rest.StartsWith('/')) {
        throw "Invalid DefaultApiHost '$RawHost': missing server hostname or IP address."
    }

    $slashIdx = $rest.IndexOf('/')
    $authority = if ($slashIdx -ge 0) { $rest.Substring(0, $slashIdx) } else { $rest }
    $pathPart = if ($slashIdx -ge 0) { $rest.Substring($slashIdx) } else { '' }

    if ([string]::IsNullOrEmpty($authority)) {
        throw "Invalid DefaultApiHost '$RawHost': missing server hostname or IP address."
    }

    $colonMatches = [regex]::Matches($authority, ':')
    if ($colonMatches.Count -gt 1) {
        throw "Invalid DefaultApiHost '$RawHost': expected a single optional :port after the host."
    }

    $hostName = $authority
    $explicitPort = $null
    if ($colonMatches.Count -eq 1) {
        $colonIdx = $authority.LastIndexOf(':')
        $hostName = $authority.Substring(0, $colonIdx)
        $portText = $authority.Substring($colonIdx + 1)

        if ([string]::IsNullOrEmpty($hostName)) {
            throw "Invalid DefaultApiHost '$RawHost': missing server hostname before port."
        }
        $parsedPort = 0
        if ([string]::IsNullOrEmpty($portText) -or $portText -notmatch '^[0-9]+$' -or -not [int]::TryParse($portText, [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535) {
            throw "Invalid DefaultApiHost '$RawHost': port '$portText' must be an integer between 1 and 65535."
        }
        $explicitPort = $parsedPort
    }

    if (-not (Test-ValidHostLiteral -HostName $hostName)) {
        throw "Invalid DefaultApiHost '$RawHost': '$hostName' is not a valid IPv4 address or DNS hostname."
    }

    $hostLower = $hostName.ToLowerInvariant()
    if ($DisallowEmulatorAndLoopback) {
        $blocked = @('10.0.2.2', 'localhost', '::1', '0.0.0.0')
        if (($blocked -contains $hostLower) -or (Test-IsIpv4Loopback -HostName $hostLower)) {
            throw "Invalid DefaultApiHost '$RawHost': emulator/loopback address '$hostLower' cannot be used for production Android APKs. Specify the pharmacy server's LAN IP or HTTPS domain (e.g., 192.168.1.100:3000 or https://pharmacy.medixmart.lk)."
        }
    }

    $normalizedPath = $pathPart.TrimEnd('/')
    if ($normalizedPath -ne '' -and $normalizedPath -ne '/api') {
        throw "Invalid DefaultApiHost '$RawHost': unsupported URL path '$pathPart'. Omit the path or end with /api."
    }

    $effectivePort = if ($null -ne $explicitPort) {
        $explicitPort
    }
    elseif ($hasExplicitScheme) {
        if ($scheme -eq 'https') { 443 } else { 80 }
    }
    else {
        $DefaultPort
    }

    $baseUrl = if ($hasExplicitScheme) {
        $normalized = $trimmed.TrimEnd('/')
        if ($normalized.EndsWith('/api')) { $normalized } else { "$normalized/api" }
    }
    else {
        $hostWithPort = if ($null -ne $explicitPort) { "${hostLower}:${explicitPort}" } else { "${hostLower}:${DefaultPort}" }
        "http://${hostWithPort}/api"
    }

    $isCleartext = ($scheme -eq 'http')
    $approvedCleartextHost = if ($isCleartext) { $hostLower } else { '' }

    return [PSCustomObject]@{
        RawInput              = $trimmed
        Scheme                = $scheme
        Host                  = $hostLower
        Port                  = $effectivePort
        BaseUrl               = $baseUrl
        IsCleartext           = $isCleartext
        ApprovedCleartextHost = $approvedCleartextHost
    }
}

function New-ReleaseNetworkSecurityConfigXml {
    <#
    .SYNOPSIS
        Renders an Android network_security_config.xml defaulting strictly to
        HTTPS (cleartextTrafficPermitted="false"), adding a single host-scoped
        cleartext exception ONLY when ApprovedCleartextHost is non-empty.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()][string]$ApprovedCleartextHost = ''
    )

    $trimmed = $ApprovedCleartextHost.Trim().ToLowerInvariant()
    if ($trimmed -ne '' -and -not (Test-ValidHostLiteral -HostName $trimmed)) {
        throw "Invalid ApprovedCleartextHost '$ApprovedCleartextHost'."
    }

    $domainSection = ''
    if ($trimmed -ne '') {
        $domainSection = "    <domain-config cleartextTrafficPermitted=`"true`">`r`n        <domain includeSubdomains=`"false`">$trimmed</domain>`r`n    </domain-config>`r`n"
    }

    return @"
<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <base-config cleartextTrafficPermitted="false">
        <trust-anchors>
            <certificates src="system" />
        </trust-anchors>
    </base-config>
$domainSection</network-security-config>
"@
}

function Invoke-WithUniqueStagingDirectory {
    <#
    .SYNOPSIS
        Creates a unique per-run temporary directory outside the user's output
        directory and guarantees only that directory is deleted in finally.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Action,
        [string]$Prefix = 'medixmart-stage'
    )

    $uniqueName = "$Prefix-$([guid]::NewGuid().ToString('N'))"
    $stagingDir = Join-Path ([System.IO.Path]::GetTempPath()) $uniqueName
    $created = $false

    try {
        New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null
        $created = $true
        return (& $Action $stagingDir)
    }
    finally {
        if ($created -and (Test-Path $stagingDir)) {
            Remove-Item -Path $stagingDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Assert-FreshInstallerArtifact {
    <#
    .SYNOPSIS
        Ensures the expected Inno Setup installer EXE exists, is non-empty, and
        was written during the current packaging run (not missing or stale).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$InstallerPath,
        [Parameter(Mandatory = $true)][datetime]$NotBeforeUtc
    )

    if (-not (Test-Path -LiteralPath $InstallerPath)) {
        throw "Inno Setup finished without producing the expected installer at '$InstallerPath'."
    }

    $item = Get-Item -LiteralPath $InstallerPath
    if ($item.Length -le 0) {
        throw "Generated installer at '$InstallerPath' is empty (0 bytes)."
    }

    if ($item.LastWriteTimeUtc -lt $NotBeforeUtc.AddSeconds(-2)) {
        throw "Installer at '$InstallerPath' appears stale (LastWriteTimeUtc=$($item.LastWriteTimeUtc.ToString('o')), expected >= $($NotBeforeUtc.ToString('o')))."
    }

    return $item
}

function Resolve-IsccExecutable {
    param([string]$ExplicitPath = '')

    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        if (-not (Test-Path -LiteralPath $ExplicitPath)) {
            throw "Specified IsccPath does not exist: '$ExplicitPath'"
        }
        return (Resolve-Path -LiteralPath $ExplicitPath).Path
    }

    $isccCmd = Get-Command 'iscc' -ErrorAction SilentlyContinue
    if ($null -ne $isccCmd) {
        return $isccCmd.Source
    }

    $candidates = @(
        'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
        'C:\Program Files\Inno Setup 6\ISCC.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe')
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) {
            return $candidate
        }
    }

    return $null
}

function Invoke-WindowsPackageArtifacts {
    <#
    .SYNOPSIS
        Packages a compiled Windows release folder into a portable ZIP (staged
        in a unique per-run temp directory), optionally compiles and verifies a
        fresh Inno Setup installer EXE, and writes SHA256SUMS.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ReleaseDir,
        [Parameter(Mandatory = $true)][string]$OutputDir,
        [Parameter(Mandatory = $true)][string]$AppVersion,
        [Parameter(Mandatory = $true)][string]$BuildNumber,
        [Parameter(Mandatory = $true)][string]$IssScriptPath,
        [Parameter(Mandatory = $true)][string]$IconPath,
        [switch]$SkipInstaller,
        [string]$IsccPath = ''
    )

    if (-not (Test-Path -LiteralPath $ReleaseDir)) {
        throw "Windows release directory does not exist: '$ReleaseDir'"
    }

    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    $resolvedOutputDir = (Resolve-Path -LiteralPath $OutputDir).Path
    $versionTag = "v$AppVersion-build$BuildNumber"

    $artifacts = New-Object System.Collections.Generic.List[string]

    # 1. Portable self-contained ZIP bundle using an isolated unique temp directory
    $portableName = "MedixmartPlus-$versionTag-windows-x64-portable.zip"
    $portablePath = Join-Path $resolvedOutputDir $portableName
    if (Test-Path -LiteralPath $portablePath) {
        Remove-Item -LiteralPath $portablePath -Force
    }

    Invoke-WithUniqueStagingDirectory -Prefix "medixmart-win-$versionTag" -Action {
        param($stagingDir)
        $bundleRoot = Join-Path $stagingDir "MedixmartPlus-$versionTag"
        New-Item -ItemType Directory -Path $bundleRoot -Force | Out-Null
        Copy-Item -Path (Join-Path $ReleaseDir '*') -Destination $bundleRoot -Recurse -Force
        Add-Type -AssemblyName 'System.IO.Compression.FileSystem'
        [System.IO.Compression.ZipFile]::CreateFromDirectory(
            $stagingDir,
            $portablePath,
            [System.IO.Compression.CompressionLevel]::Optimal,
            $false
        )
    }

    if (-not (Test-Path -LiteralPath $portablePath) -or (Get-Item -LiteralPath $portablePath).Length -le 0) {
        throw "Failed to create portable archive at '$portablePath'."
    }
    $artifacts.Add($portablePath)
    Write-Host "Created portable bundle: $portablePath" -ForegroundColor Green

    # 2. Inno Setup installer EXE (required to be fresh whenever ISCC runs)
    if (-not $SkipInstaller) {
        $resolvedIscc = Resolve-IsccExecutable -ExplicitPath $IsccPath
        if ($null -ne $resolvedIscc) {
            $installerPath = Join-Path $resolvedOutputDir "MedixmartPlus-Setup-$versionTag-x64.exe"
            if (Test-Path -LiteralPath $installerPath) {
                Remove-Item -LiteralPath $installerPath -Force
            }

            $invokeStartUtc = (Get-Date).ToUniversalTime()
            $isccArgs = @(
                "/DMyAppVersion=$AppVersion",
                "/DMyAppBuild=$BuildNumber",
                "/DBuildOutputDir=$ReleaseDir",
                "/DOutputDir=$resolvedOutputDir",
                "/DIconFile=$IconPath",
                $IssScriptPath
            )

            Write-Host ">> $resolvedIscc $($isccArgs -join ' ')" -ForegroundColor Cyan
            $issDir = Split-Path -Parent $IssScriptPath
            Push-Location $issDir
            try {
                & $resolvedIscc @isccArgs
                if ($LASTEXITCODE -ne 0) {
                    throw "Inno Setup failed with exit code ${LASTEXITCODE}."
                }
            }
            finally {
                Pop-Location
            }

            [void](Assert-FreshInstallerArtifact -InstallerPath $installerPath -NotBeforeUtc $invokeStartUtc)
            $artifacts.Add($installerPath)
            Write-Host "Created verified Windows installer: $installerPath" -ForegroundColor Green
        }
        else {
            Write-Warning "Inno Setup 6 (ISCC.exe) was not found. Portable ZIP created successfully."
            Write-Host "Install Inno Setup 6 and re-run this script (or pass -SkipInstaller for explicit portable-only builds)." -ForegroundColor Yellow
        }
    }

    # 3. SHA-256 Checksums
    $checksumPath = Join-Path $resolvedOutputDir "SHA256SUMS-$versionTag.txt"
    $checksumLines = foreach ($artifact in $artifacts) {
        $hash = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $(Split-Path -Leaf $artifact)"
    }
    Set-Content -Path $checksumPath -Value $checksumLines -Encoding ASCII

    return [PSCustomObject]@{
        Artifacts    = @($artifacts)
        ChecksumPath = $checksumPath
        VersionTag   = $versionTag
    }
}
