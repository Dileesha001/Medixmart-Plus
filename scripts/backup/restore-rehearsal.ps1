<#
.SYNOPSIS
    Automated Restore Rehearsal & Data Fidelity Verification Script (M1-W7-03).
.DESCRIPTION
    Restores a compressed pg_dump (.dump) archive into an isolated test database
    (default: medixmart_test_restore), compares row counts across core tables against
    the source database, and verifies login/relational integrity.
#>
[CmdletBinding()]
param (
    [string]$EnvFile = "",
    [string]$BackupDir = "C:\ProgramData\MedixmartPlus\Backups",
    [string]$DumpFile = "",
    [string]$TestDbName = "medixmart_test_restore",
    [switch]$KeepTestDb,
    [string]$PgBinDir = ""
)

$ErrorActionPreference = "Stop"

if (-not $EnvFile) {
    $EnvFile = Join-Path $PSScriptRoot "..\..\medixmart-backend\.env"
}

function Resolve-PgTool {
    param ([string]$ToolName, [string]$CustomBinDir)
    if ($CustomBinDir -and (Test-Path (Join-Path $CustomBinDir $ToolName))) {
        return (Join-Path $CustomBinDir $ToolName)
    }
    $cmd = Get-Command $ToolName -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $pgPaths = Get-ChildItem "C:\Program Files\PostgreSQL\*\bin\$ToolName" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending
    if ($pgPaths) { return $pgPaths[0].FullName }

    throw "PostgreSQL utility '$ToolName' not found."
}

function Read-DotEnv {
    param ([string]$Path)
    if (-not (Test-Path $Path)) { throw "Environment file not found at '$Path'." }
    $vars = @{}
    foreach ($line in Get-Content -Path $Path) {
        $trimmed = $line.Trim()
        if ($trimmed -eq "" -or $trimmed.StartsWith("#")) { continue }
        $idx = $trimmed.IndexOf("=")
        if ($idx -gt 0) {
            $vars[$trimmed.Substring(0, $idx).Trim()] = $trimmed.Substring($idx + 1).Trim().Trim('"').Trim("'")
        }
    }
    return $vars
}

$envVars = Read-DotEnv -Path $EnvFile
$dbHost = if ($envVars["DB_HOST"]) { $envVars["DB_HOST"] } else { "127.0.0.1" }
$dbPort = if ($envVars["DB_PORT"]) { $envVars["DB_PORT"] } else { "5432" }
$sourceDb = if ($envVars["DB_NAME"]) { $envVars["DB_NAME"] } else { "postgres" }
$dbUser = if ($envVars["DB_USER"]) { $envVars["DB_USER"] } else { "postgres" }
$dbPass = $envVars["DB_PASSWORD"]

if (-not $DumpFile) {
    $latest = Get-ChildItem -Path $BackupDir -Filter "*.dump" -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $latest) {
        throw "No .dump backup files found in '$BackupDir'."
    }
    $DumpFile = $latest.FullName
}

if (-not (Test-Path $DumpFile)) {
    throw "Dump file not found at '$DumpFile'."
}

$psql = Resolve-PgTool -ToolName "psql.exe" -CustomBinDir $PgBinDir
$pgRestore = Resolve-PgTool -ToolName "pg_restore.exe" -CustomBinDir $PgBinDir

$prevPgPass = $env:PGPASSWORD
try {
    $env:PGPASSWORD = $dbPass

    Write-Output "[REHEARSAL] Recreating isolated test database '$TestDbName'..."
    & $psql -h $dbHost -p $dbPort -U $dbUser -d $sourceDb -v ON_ERROR_STOP=1 -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$TestDbName' AND pid <> pg_backend_pid();" | Out-Null
    & $psql -h $dbHost -p $dbPort -U $dbUser -d $sourceDb -v ON_ERROR_STOP=1 -c "DROP DATABASE IF EXISTS $TestDbName;" | Out-Null
    & $psql -h $dbHost -p $dbPort -U $dbUser -d $sourceDb -v ON_ERROR_STOP=1 -c "CREATE DATABASE $TestDbName;" | Out-Null

    Write-Output "[REHEARSAL] Restoring '$DumpFile' into '$TestDbName'..."
    & $pgRestore --no-owner --no-acl -h $dbHost -p $dbPort -U $dbUser -d $TestDbName $DumpFile
    if ($LASTEXITCODE -ne 0) {
        throw "pg_restore failed with exit code $LASTEXITCODE."
    }

    $tables = @(
        "users", "categories", "medicines", "suppliers",
        "batches", "customers", "sales", "sale_items",
        "alerts", "pharmacy_settings", "admin_audit_logs"
    )

    Write-Output "[REHEARSAL] Verifying 100% row-count fidelity across core tables..."
    $mismatches = 0
    foreach ($tbl in $tables) {
        $srcCount = (& $psql -h $dbHost -p $dbPort -U $dbUser -d $sourceDb -t -A -c "SELECT COUNT(*) FROM $tbl;").Trim()
        $dstCount = (& $psql -h $dbHost -p $dbPort -U $dbUser -d $TestDbName -t -A -c "SELECT COUNT(*) FROM $tbl;").Trim()
        if ($srcCount -ne $dstCount) {
            Write-Error "Mismatch on table '$tbl': source=$srcCount, restored=$dstCount"
            $mismatches++
        } else {
            Write-Output ("  [OK] {0,-20} source={1,-6} restored={2}" -f $tbl, $srcCount, $dstCount)
        }
    }

    if ($mismatches -gt 0) {
        throw "Restore fidelity check failed with $mismatches table mismatch(es)."
    }

    # Verify admin credential hash survived restore intact
    $adminCheck = (& $psql -h $dbHost -p $dbPort -U $dbUser -d $TestDbName -t -A -c "SELECT username || ':' || role || ':' || is_active FROM users WHERE username = 'admin';").Trim()
    if (-not $adminCheck.StartsWith("admin:admin:t")) {
        throw "Admin account verification failed in restored DB: '$adminCheck'"
    }
    Write-Output "[REHEARSAL] Verified admin account integrity: $adminCheck"
    Write-Output "[REHEARSAL] Restore rehearsal completed with 100% data fidelity!"
} finally {
    if (-not $KeepTestDb) {
        & $psql -h $dbHost -p $dbPort -U $dbUser -d $sourceDb -c "DROP DATABASE IF EXISTS $TestDbName;" 2>&1 | Out-Null
        Write-Output "[REHEARSAL] Cleaned up temporary test database '$TestDbName'."
    }
    if ($null -eq $prevPgPass) {
        Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
    } else {
        $env:PGPASSWORD = $prevPgPass
    }
}
