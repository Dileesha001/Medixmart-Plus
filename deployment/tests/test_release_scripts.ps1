<#
.SYNOPSIS
    Automated verification tests for Medixmart Plus Windows & Android release
    scripts and helpers (covering PR #41 review items #1-#5).

.USAGE
    powershell -ExecutionPolicy Bypass -File .\deployment\tests\test_release_scripts.ps1
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $scriptDir '..\..')).Path
. (Join-Path $repoRoot 'deployment\lib\ReleaseHelpers.ps1')

$passed = 0
$failed = 0

function Test-Case {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][scriptblock]$Body
    )

    try {
        & $Body
        Write-Host "  [PASS] $Name" -ForegroundColor Green
        $script:passed++
    }
    catch {
        Write-Host "  [FAIL] $Name" -ForegroundColor Red
        Write-Host "         $($_.Exception.Message)" -ForegroundColor Red
        $script:failed++
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "Assertion failed: $Message" }
}

function Assert-Throws {
    param([scriptblock]$Action, [string]$ExpectedPattern = '')
    $threw = $false
    $msg = ''
    try {
        & $Action
    }
    catch {
        $threw = $true
        $msg = $_.Exception.Message
    }
    if (-not $threw) {
        throw "Expected action to throw (pattern: '$ExpectedPattern'), but it succeeded."
    }
    if ($ExpectedPattern -ne '' -and $msg -notmatch $ExpectedPattern) {
        throw "Expected error matching '$ExpectedPattern', got: '$msg'"
    }
}

function Invoke-ChildPowerShellScript {
    param(
        [Parameter(Mandatory = $true)][string]$ScriptPath,
        [string[]]$Arguments = @()
    )

    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $ScriptPath @Arguments 2>&1
        $code = $LASTEXITCODE
        return [PSCustomObject]@{
            ExitCode = $code
            Output   = ($output | ForEach-Object { $_.ToString() }) -join "`n"
        }
    }
    finally {
        $ErrorActionPreference = $prevPref
    }
}

Write-Host "=== Medixmart Plus Release Scripts Verification Suite ===" -ForegroundColor Cyan

# ---------------------------------------------------------------------------
# 1. Android Network Security Config Scoping
# ---------------------------------------------------------------------------
Test-Case "Main Android network_security_config.xml defaults strictly to HTTPS (no cleartext)" {
    $xmlPath = Join-Path $repoRoot 'medixmart_app\android\app\src\main\res\xml\network_security_config.xml'
    [xml]$doc = Get-Content -Path $xmlPath -Raw
    $baseCfg = $doc.'network-security-config'.'base-config'
    Assert-True ($baseCfg.cleartextTrafficPermitted -eq 'false') "Expected base-config cleartextTrafficPermitted='false'"
    $domainCfgs = @($doc.SelectNodes('//domain-config'))
    Assert-True ($domainCfgs.Count -eq 0) "Main network_security_config.xml must not hardcode cleartext domain-config entries"
}

Test-Case "Debug Android network_security_config.xml limits cleartext to local loopback only" {
    $xmlPath = Join-Path $repoRoot 'medixmart_app\android\app\src\debug\res\xml\network_security_config.xml'
    [xml]$doc = Get-Content -Path $xmlPath -Raw
    $baseCfg = $doc.'network-security-config'.'base-config'
    Assert-True ($baseCfg.cleartextTrafficPermitted -eq 'false') "Expected debug base-config cleartextTrafficPermitted='false'"
    $domains = @($doc.SelectNodes('//domain-config[@cleartextTrafficPermitted="true"]/domain') | ForEach-Object { $_.InnerText.Trim() })
    Assert-True ($domains.Count -eq 3) "Expected 3 loopback domains in debug config, got $($domains.Count)"
    Assert-True ($domains -contains '10.0.2.2' -and $domains -contains '127.0.0.1' -and $domains -contains 'localhost') "Missing expected debug loopback domains"
}

Test-Case "Generated release network_security_config.xml scopes HTTP strictly to approved host or HTTPS-only" {
    [xml]$httpsDoc = New-ReleaseNetworkSecurityConfigXml -ApprovedCleartextHost ''
    Assert-True ($httpsDoc.'network-security-config'.'base-config'.cleartextTrafficPermitted -eq 'false') "HTTPS-only base-config must disable cleartext"
    Assert-True (@($httpsDoc.SelectNodes('//domain-config')).Count -eq 0) "HTTPS-only config must emit 0 domain-config blocks"

    [xml]$lanDoc = New-ReleaseNetworkSecurityConfigXml -ApprovedCleartextHost '192.168.1.100'
    Assert-True ($lanDoc.'network-security-config'.'base-config'.cleartextTrafficPermitted -eq 'false') "LAN config base-config must keep cleartext disabled for unrelated hosts"
    $domains = @($lanDoc.SelectNodes('//domain-config[@cleartextTrafficPermitted="true"]/domain') | ForEach-Object { $_.InnerText.Trim() })
    Assert-True ($domains.Count -eq 1 -and $domains[0] -eq '192.168.1.100') "Expected single approved domain 192.168.1.100"
    Assert-True (-not ($domains -contains 'example.com') -and -not ($domains -contains '192.168.1.99')) "Unrelated HTTP hosts must not be permitted"
}

# ---------------------------------------------------------------------------
# 2. Malformed Build Host Rejection & Valid LAN/HTTPS Acceptance
# ---------------------------------------------------------------------------
Test-Case "Resolve-ValidatedApiHost rejects unsupported schemes, empty hosts, bad ports, and malformed IPs" {
    $badCases = @(
        @{ Input = ''; Pattern = 'empty' },
        @{ Input = '   '; Pattern = 'empty' },
        @{ Input = 'ftp://server'; Pattern = 'unsupported scheme' },
        @{ Input = 'ws://192.168.1.100:3000'; Pattern = 'unsupported scheme' },
        @{ Input = 'http://'; Pattern = 'missing server hostname' },
        @{ Input = 'https://'; Pattern = 'missing server hostname' },
        @{ Input = ':3000'; Pattern = 'missing server hostname' },
        @{ Input = 'http:///api'; Pattern = 'missing server hostname' },
        @{ Input = '192.168.1.100:0'; Pattern = 'between 1 and 65535' },
        @{ Input = '192.168.1.100:99999'; Pattern = 'between 1 and 65535' },
        @{ Input = '192.168.1.100:abc'; Pattern = 'between 1 and 65535' },
        @{ Input = '192.168.1.100:'; Pattern = 'between 1 and 65535' },
        @{ Input = '999.999.1.1'; Pattern = 'not a valid IPv4' },
        @{ Input = '192.168.1'; Pattern = 'not a valid IPv4' },
        @{ Input = '192.168.1.100 3000'; Pattern = 'whitespace' },
        @{ Input = 'user:pass@192.168.1.100'; Pattern = 'no credentials' }
    )
    foreach ($c in $badCases) {
        Assert-Throws -Action { Resolve-ValidatedApiHost -RawHost $c.Input | Out-Null } -ExpectedPattern $c.Pattern
    }
}

Test-Case "Resolve-ValidatedApiHost accepts valid LAN IPv4 and HTTPS pharmacy hosts" {
    $r1 = Resolve-ValidatedApiHost -RawHost '192.168.1.100' -DisallowEmulatorAndLoopback
    Assert-True ($r1.BaseUrl -eq 'http://192.168.1.100:3000/api') "Unexpected BaseUrl: $($r1.BaseUrl)"
    Assert-True ($r1.ApprovedCleartextHost -eq '192.168.1.100') "Unexpected ApprovedCleartextHost: $($r1.ApprovedCleartextHost)"

    $r2 = Resolve-ValidatedApiHost -RawHost 'http://192.168.1.100:4000/api/' -DisallowEmulatorAndLoopback
    Assert-True ($r2.BaseUrl -eq 'http://192.168.1.100:4000/api') "Unexpected BaseUrl: $($r2.BaseUrl)"
    Assert-True ($r2.Port -eq 4000) "Unexpected port: $($r2.Port)"

    $r3 = Resolve-ValidatedApiHost -RawHost 'https://pharmacy.medixmart.lk:8443' -DisallowEmulatorAndLoopback
    Assert-True ($r3.BaseUrl -eq 'https://pharmacy.medixmart.lk:8443/api') "Unexpected BaseUrl: $($r3.BaseUrl)"
    Assert-True (-not $r3.IsCleartext) "HTTPS host should not be cleartext"
    Assert-True ($r3.ApprovedCleartextHost -eq '') "HTTPS host must not set ApprovedCleartextHost"

    # DNS names starting with '127.' must NOT be mistaken for 127.0.0.0/8 IPv4 loopback
    $r4 = Resolve-ValidatedApiHost -RawHost 'https://127.example.org' -DisallowEmulatorAndLoopback
    Assert-True ($r4.BaseUrl -eq 'https://127.example.org/api') "Unexpected BaseUrl for 127.example.org: $($r4.BaseUrl)"
    Assert-True ($r4.Host -eq '127.example.org') "Unexpected host: $($r4.Host)"
}

Test-Case "Windows and Android build scripts fail fast on malformed -DefaultApiHost (ftp://server)" {
    $winScript = Join-Path $repoRoot 'deployment\windows\build-release.ps1'
    $andScript = Join-Path $repoRoot 'deployment\android\build-release.ps1'

    $winRes = Invoke-ChildPowerShellScript -ScriptPath $winScript -Arguments @('-DefaultApiHost', 'ftp://server', '-SkipChecks')
    Assert-True ($winRes.ExitCode -ne 0) "Windows script must exit non-zero for ftp://server"
    Assert-True ($winRes.Output -match 'unsupported scheme') "Windows script error must explain unsupported scheme, got: $($winRes.Output)"

    $andRes = Invoke-ChildPowerShellScript -ScriptPath $andScript -Arguments @('-DefaultApiHost', 'ftp://server', '-SkipChecks')
    Assert-True ($andRes.ExitCode -ne 0) "Android script must exit non-zero for ftp://server"
    Assert-True ($andRes.Output -match 'unsupported scheme') "Android script error must explain unsupported scheme, got: $($andRes.Output)"
}

# ---------------------------------------------------------------------------
# 3. Keep Emulator Defaults Out of Production Android APKs
# ---------------------------------------------------------------------------
Test-Case "Android production build script rejects missing DefaultApiHost, emulator, and full 127.0.0.0/8 loopback block" {
    $andScript = Join-Path $repoRoot 'deployment\android\build-release.ps1'

    $missingRes = Invoke-ChildPowerShellScript -ScriptPath $andScript -Arguments @('-SkipChecks')
    Assert-True ($missingRes.ExitCode -ne 0) "Android script must reject missing DefaultApiHost in production"
    Assert-True ($missingRes.Output -match 'DefaultApiHost is required') "Expected actionable DefaultApiHost required error, got: $($missingRes.Output)"

    foreach ($emuHost in @('10.0.2.2', 'http://10.0.2.2:3000', '127.0.0.1:3000', '127.0.0.2:3000', 'https://127.255.255.254', 'localhost:3000')) {
        Assert-Throws -Action { Resolve-ValidatedApiHost -RawHost $emuHost -DisallowEmulatorAndLoopback | Out-Null } -ExpectedPattern 'emulator/loopback'
        $res = Invoke-ChildPowerShellScript -ScriptPath $andScript -Arguments @('-DefaultApiHost', $emuHost, '-SkipChecks')
        Assert-True ($res.ExitCode -ne 0) "Android script must reject $emuHost"
        Assert-True ($res.Output -match 'emulator/loopback') "Expected emulator/loopback error for $emuHost, got: $($res.Output)"
    }
}

# ---------------------------------------------------------------------------
# 4 & 5. Windows Missing/Stale Installer Detection + Staging Sentinel Protection
# ---------------------------------------------------------------------------
$testSandbox = Join-Path ([System.IO.Path]::GetTempPath()) "medixmart-release-tests-$([guid]::NewGuid().ToString('N'))"
try {
    $fakeReleaseDir = Join-Path $testSandbox 'fake_release'
    $fakeIss = Join-Path $testSandbox 'fake.iss'
    $fakeIcon = Join-Path $testSandbox 'app_icon.ico'
    New-Item -ItemType Directory -Path (Join-Path $fakeReleaseDir 'data') -Force | Out-Null
    Set-Content -Path (Join-Path $fakeReleaseDir 'MedixmartPlus.exe') -Value 'dummy-exe' -Encoding ASCII
    Set-Content -Path (Join-Path $fakeReleaseDir 'data\app.so') -Value 'dummy-aot' -Encoding ASCII
    Set-Content -Path $fakeIss -Value '; fake iss' -Encoding ASCII
    Set-Content -Path $fakeIcon -Value 'icon' -Encoding ASCII

    Test-Case "Windows portable-only workflow (-SkipInstaller) preserves sentinel file in existing _staging folder" {
        $outDir = Join-Path $testSandbox 'out_portable'
        $existingStaging = Join-Path $outDir '_staging_v1.0.0-build1'
        New-Item -ItemType Directory -Path $existingStaging -Force | Out-Null
        $sentinel = Join-Path $existingStaging 'sentinel.txt'
        Set-Content -Path $sentinel -Value 'DO_NOT_DELETE' -Encoding ASCII

        $beforeTemp = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -Directory -Filter 'medixmart-win-v1.0.0-build1-*' -ErrorAction SilentlyContinue)

        $res = Invoke-WindowsPackageArtifacts `
            -ReleaseDir $fakeReleaseDir `
            -OutputDir $outDir `
            -AppVersion '1.0.0' `
            -BuildNumber '1' `
            -IssScriptPath $fakeIss `
            -IconPath $fakeIcon `
            -SkipInstaller

        Assert-True ($res.Artifacts.Count -eq 1) "Expected exactly 1 portable artifact"
        Assert-True (Test-Path -LiteralPath $res.Artifacts[0]) "Portable ZIP must exist"
        Assert-True (Test-Path -LiteralPath $res.ChecksumPath) "SHA256SUMS file must exist"
        Assert-True (Test-Path -LiteralPath $sentinel) "Existing sentinel file in _staging folder must survive successful build"
        Assert-True ((Get-Content -LiteralPath $sentinel -Raw).Trim() -eq 'DO_NOT_DELETE') "Sentinel contents must remain untouched"

        $afterTemp = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -Directory -Filter 'medixmart-win-v1.0.0-build1-*' -ErrorAction SilentlyContinue)
        Assert-True ($afterTemp.Count -eq $beforeTemp.Count) "Unique temp staging folder must be cleaned up"
    }

    Test-Case "Windows packaging fails if ISCC exits 0 without producing installer EXE, and sentinel survives" {
        $outDir = Join-Path $testSandbox 'out_missing_exe'
        $existingStaging = Join-Path $outDir '_staging_v1.0.0-build1'
        New-Item -ItemType Directory -Path $existingStaging -Force | Out-Null
        $sentinel = Join-Path $existingStaging 'sentinel.txt'
        Set-Content -Path $sentinel -Value 'KEEP_ME_ON_FAILURE' -Encoding ASCII

        # Pre-create a STALE installer EXE to confirm it is cleared and not hashed as fresh
        $staleExe = Join-Path $outDir 'MedixmartPlus-Setup-v1.0.0-build1-x64.exe'
        Set-Content -Path $staleExe -Value 'stale-installer-bytes' -Encoding ASCII
        (Get-Item -LiteralPath $staleExe).LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddHours(-2)

        $noopIscc = Join-Path $testSandbox 'iscc_noop.cmd'
        Set-Content -Path $noopIscc -Value "@echo off`r`nexit /b 0" -Encoding ASCII

        Assert-Throws -Action {
            Invoke-WindowsPackageArtifacts `
                -ReleaseDir $fakeReleaseDir `
                -OutputDir $outDir `
                -AppVersion '1.0.0' `
                -BuildNumber '1' `
                -IssScriptPath $fakeIss `
                -IconPath $fakeIcon `
                -IsccPath $noopIscc | Out-Null
        } -ExpectedPattern 'without producing the expected installer'

        Assert-True (-not (Test-Path -LiteralPath $staleExe)) "Stale installer EXE must be cleared before ISCC runs"
        Assert-True (Test-Path -LiteralPath $sentinel) "Sentinel file must survive failed installer verification"
        Assert-True ((Get-Content -LiteralPath $sentinel -Raw).Trim() -eq 'KEEP_ME_ON_FAILURE') "Sentinel contents must remain intact after failure"
    }

    Test-Case "Assert-FreshInstallerArtifact rejects stale installer timestamps" {
        $staleFile = Join-Path $testSandbox 'stale.exe'
        Set-Content -Path $staleFile -Value 'old-bytes' -Encoding ASCII
        $nowUtc = (Get-Date).ToUniversalTime()
        (Get-Item -LiteralPath $staleFile).LastWriteTimeUtc = $nowUtc.AddMinutes(-10)

        Assert-Throws -Action {
            Assert-FreshInstallerArtifact -InstallerPath $staleFile -NotBeforeUtc $nowUtc | Out-Null
        } -ExpectedPattern 'appears stale'
    }

    Test-Case "Windows packaging succeeds when ISCC writes a fresh installer EXE and records both SHA-256 hashes" {
        $outDir = Join-Path $testSandbox 'out_fresh_exe'
        $freshIscc = Join-Path $testSandbox 'iscc_fresh.cmd'
        $expectedExe = Join-Path $outDir 'MedixmartPlus-Setup-v1.0.0-build1-x64.exe'
        Set-Content -Path $freshIscc -Value "@echo off`r`necho fresh-setup-payload> `"$expectedExe`"`r`nexit /b 0" -Encoding ASCII

        $res = Invoke-WindowsPackageArtifacts `
            -ReleaseDir $fakeReleaseDir `
            -OutputDir $outDir `
            -AppVersion '1.0.0' `
            -BuildNumber '1' `
            -IssScriptPath $fakeIss `
            -IconPath $fakeIcon `
            -IsccPath $freshIscc

        Assert-True ($res.Artifacts.Count -eq 2) "Expected portable ZIP + Setup EXE (2 artifacts)"
        Assert-True (Test-Path -LiteralPath $expectedExe) "Fresh installer EXE must exist"
        $sums = Get-Content -LiteralPath $res.ChecksumPath
        Assert-True ($sums.Count -eq 2) "SHA256SUMS must contain 2 checksum lines"
        Assert-True (($sums -join "`n") -match 'MedixmartPlus-Setup-v1\.0\.0-build1-x64\.exe') "SHA256SUMS must include installer EXE"
    }

    Test-Case "Invoke-WithUniqueStagingDirectory cleans up its unique folder when action throws" {
        $state = @{ Path = '' }
        Assert-Throws -Action {
            Invoke-WithUniqueStagingDirectory -Prefix 'medixmart-fail-test' -Action {
                param($dir)
                $state.Path = $dir
                Set-Content -Path (Join-Path $dir 'partial.txt') -Value 'partial' -Encoding ASCII
                throw 'simulated-compression-failure'
            }
        } -ExpectedPattern 'simulated-compression-failure'

        Assert-True ($state.Path -ne '') "Staging path should have been created"
        Assert-True (-not (Test-Path -LiteralPath $state.Path)) "Unique temp staging directory must be removed in finally block on failure"
    }
}
finally {
    if (Test-Path -LiteralPath $testSandbox) {
        Remove-Item -LiteralPath $testSandbox -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
Write-Host "Summary: $passed passed, $failed failed." -ForegroundColor $(if ($failed -eq 0) { 'Green' } else { 'Red' })
if ($failed -gt 0) {
    exit 1
}
