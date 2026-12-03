# Medixmart Plus — Automated Database Backup & Restore Verification Guide (M1-W7-03)

**Owner:** Member 1 (System Architect & Backend Lead)  
**Database:** PostgreSQL 17  
**Scripts:** [`scripts/backup/backup.ps1`](../../scripts/backup/backup.ps1) & [`scripts/backup/restore-rehearsal.ps1`](../../scripts/backup/restore-rehearsal.ps1)

---

## 1. Backup Architecture & Security Controls

- **Format:** PostgreSQL custom compressed format (`pg_dump -Fc -Z 6`), supporting selective table restores, parallel restore, and integrity verification via `pg_restore --list`.
- **Storage Location:** `C:\ProgramData\MedixmartPlus\Backups` — **strictly outside** the Git repository so dumps are never accidentally committed.
- **OS Permissions:** `backup.ps1` applies `icacls /inheritance:r` granting Full Control only to `SYSTEM`, `Administrators`, and the service account user.
- **Credential Hygiene:** Database credentials are read dynamically from `medixmart-backend/.env` at runtime via `PGPASSWORD` and cleared in the `finally` block.
- **Retention Policy:** Retains **30 daily backups** (`-RetentionDays 30`) and automatically prunes older `.dump` files.

---

## 2. Running a Manual Backup

```powershell
powershell -ExecutionPolicy Bypass -File "e:\Medixmart-Plus\scripts\backup\backup.ps1"
```

---

## 3. Scheduling Daily Backups (Windows Task Scheduler)

Register a daily 02:00 AM automated backup task as Administrator:

```powershell
schtasks /Create /TN "MedixmartPlus_Daily_DB_Backup" `
  /TR "powershell.exe -NoProfile -ExecutionPolicy Bypass -File e:\Medixmart-Plus\scripts\backup\backup.ps1" `
  /SC DAILY /ST 02:00 /RU SYSTEM /RL HIGHEST /F
```

---

## 4. Rehearsing & Verifying Restoration

Run the automated restore rehearsal script to restore the latest `.dump` into an isolated `medixmart_test_restore` database and verify 100% row-count fidelity and admin account integrity:

```powershell
powershell -ExecutionPolicy Bypass -File "e:\Medixmart-Plus\scripts\backup\restore-rehearsal.ps1"
```

Pass `-KeepTestDb` if you want to inspect `medixmart_test_restore` manually in `psql` or pgAdmin after the check.

