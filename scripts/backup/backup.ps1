<#
.SYNOPSIS
    Automated PostgreSQL Backup Script for Medixmart Plus (M1-W7-03).
.DESCRIPTION
    Creates compressed, timestamped PostgreSQL custom-format (.dump) backups using pg_dump -Fc,
    stores them outside the repository with restricted OS permissions, validates the archive
    with pg_restore --list, and enforces a 30-day retention policy.
#>
[CmdletBinding()]
param (
    [string]$EnvFile = "",
    [string]$BackupDir = "C:\ProgramData\MedixmartPlus\Backups",
    [int]$RetentionDays = 30,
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

    throw "PostgreSQL utility '$ToolName' not found. Ensure PostgreSQL bin directory is installed or pass -PgBinDir."
}

function Read-DotEnv {
    param ([string]$Path)
    if (-not (Test-Path $Path)) {
        throw "Environment file not found at '$Path'."
    }
    $vars = @{}
    foreach ($line in Get-Content -Path $Path) {
        $trimmed = $line.Trim()
        if ($trimmed -eq "" -or $trimmed.StartsWith("#")) { continue }
        $idx = $trimmed.IndexOf("=")
        if ($idx -gt 0) {
            $k = $trimmed.Substring(0, $idx).Trim()
            $v = $trimmed.Substring($idx + 1).Trim().Trim('"').Trim("'")
            $vars[$k] = $v
        }
    }
    return $vars
}

$envVars = Read-DotEnv -Path $EnvFile
$dbHost = if ($envVars["DB_HOST"]) { $envVars["DB_HOST"] } else { "127.0.0.1" }
$dbPort = if ($envVars["DB_PORT"]) { $envVars["DB_PORT"] } else { "5432" }
$dbName = if ($envVars["DB_NAME"]) { $envVars["DB_NAME"] } else { "postgres" }
$dbUser = if ($envVars["DB_USER"]) { $envVars["DB_USER"] } else { "postgres" }
$dbPass = $envVars["DB_PASSWORD"]

if (-not $dbPass) {
    throw "DB_PASSWORD is missing in '$EnvFile'."
}

$pgDump = Resolve-PgTool -ToolName "pg_dump.exe" -CustomBinDir $PgBinDir
$pgRestore = Resolve-PgTool -ToolName "pg_restore.exe" -CustomBinDir $PgBinDir

# Ensure off-repo backup directory exists
if (-not (Test-Path $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
}

# Harden directory ACLs (restrict to SYSTEM, Administrators, and current user)
try {
    $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    & icacls $BackupDir /inheritance:r /grant:r "SYSTEM:(OI)(CI)F" "Administrators:(OI)(CI)F" "${currentUser}:(OI)(CI)F" 2>&1 | Out-Null
} catch {
    Write-Warning "[BACKUP] Could not tighten ACLs on '$BackupDir' (may require Administrator privileges): $_"
}

$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$dumpFileName = "medixmart_${dbName}_${timestamp}.dump"
$dumpPath = Join-Path $BackupDir $dumpFileName
$logPath = Join-Path $BackupDir "backup.log"

function Write-BackupLog {
    param ([string]$Message)
    $entry = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Message
    Write-Output $entry
    Add-Content -Path $logPath -Value $entry
}

$prevPgPass = $env:PGPASSWORD
try {
    $env:PGPASSWORD = $dbPass

    Write-BackupLog "Starting pg_dump -Fc for database '$dbName' on ${dbHost}:${dbPort} -> $dumpPath"
    & $pgDump -Fc -Z 6 -h $dbHost -p $dbPort -U $dbUser -f $dumpPath $dbName
    if ($LASTEXITCODE -ne 0) {
        throw "pg_dump exited with code $LASTEXITCODE."
    }

    if (-not (Test-Path $dumpPath) -or (Get-Item $dumpPath).Length -eq 0) {
        throw "Backup file '$dumpPath' is missing or empty."
    }

    # Validate archive readability using pg_restore --list
    & $pgRestore --list $dumpPath | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "pg_restore --list archive verification failed with code $LASTEXITCODE."
    }

    $sizeKb = [Math]::Round((Get-Item $dumpPath).Length / 1KB, 2)
    Write-BackupLog "Backup verified successfully ($sizeKb KB): $dumpPath"

    # Enforce retention policy
    $cutoff = (Get-Date).AddDays(-$RetentionDays)
    $expiredFiles = Get-ChildItem -Path $BackupDir -Filter "*.dump" | Where-Object { $_.LastWriteTime -lt $cutoff }
    $deletedCount = 0
    foreach ($file in $expiredFiles) {
        Remove-Item -Path $file.FullName -Force
        $deletedCount++
    }
    Write-BackupLog "Retention policy applied (keep $RetentionDays days): removed $deletedCount expired backup(s)."

    # Output final path for caller scripts
    Write-Output "BACKUP_PATH=$dumpPath"
} finally {
    if ($null -eq $prevPgPass) {
        Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
    } else {
        $env:PGPASSWORD = $prevPgPass
    }
}
