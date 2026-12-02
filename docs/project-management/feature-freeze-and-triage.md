# Medixmart Plus — Feature Freeze & Bug Triage Register (M1-W7-01)

**Owner:** Member 1 (System Architect & Backend Lead) in coordination with Member 6 (QA & Reports Lead)  
**Target Branch:** `dev` -> Release Candidate (`rc-v1.0`)  
**Status:** **Feature Freeze Active — Zero Open P1/P2 Backend Defects**

---

## 1. Feature Freeze Policy (Sprint 4 Scope Lock)

Effective immediately entering Week 7:
- **Frozen:** All core database schemas (`01`–`08`), REST API contracts (`/api/auth`, `/api/users`, `/api/categories`, `/api/medicines`, `/api/alerts`, `/api/sales`, `/api/jobs`, `/api/admin`), and FEFO / locking / alert engines.
- **Permitted Changes Only:**
  1. **P1 / P2 Bug Fixes** verified with regression tests.
  2. **Security Hardening & Performance Tuning** (`M1-W7-02`: rate limiting, `npm audit` remediation, `EXPLAIN ANALYZE` indexing).
  3. **Backup Automation & On-Premise Deployment** (`M1-W7-03`, `M1-W8-*`).
- **Deferred:** Any non-essential feature requests are logged for `v1.1` post-handover.

---

## 2. Codebase Hygiene & Debug Audit (`medixmart-backend/src/`)

| Audit Check | Result | Details |
| :--- | :--- | :--- |
| **Temporary Debug Endpoints** | Pass | `/api/test/*` gated by `src/middleware/devOnly.js` (`403 DEV_ENDPOINT_DISABLED` in `production`). |
| **Stray `console.log` / Debug Code** | Pass | Removed dead `pool.on('connect')` debug stub in `src/config/db.js`. HTTP request logging & slow-query warnings gated by `!config.isProduction`. |
| **Unresolved `TODO` / `FIXME` / `HACK`** | Pass | `0` unresolved markers across `medixmart-backend/src/`. |
| **Sensitive Data in Logs** | Pass | Global error handler masks stack traces/SQL internals in production; `admin_audit_logs` strips passwords, hashes, and tokens. |

---

## 3. Severity Ratings & Defect Triage Matrix

| Severity | Definition | SLA | Open Count |
| :--- | :--- | :--- | :---: |
| **P1 (Critical)** | Data corruption, overselling, auth/RBAC bypass, server crash, or backup failure | Immediate blocker | **0** |
| **P2 (High)** | Broken core workflow, failed integration test, or > 500ms unindexed query | Fix before RC sign-off | **0** |
| **P3 (Medium)** | Non-blocking UI/message polish or edge-case validation improvement | Fix if low-risk | **0** |
| **P4 (Low)** | Cosmetic or future enhancement (`v1.1` backlog) | Defer | **0** |

---

## 4. Automated Verification Baseline

- **Backend Integration Suite:** `14 / 14` suites passing (`npm test` in `medixmart-backend/`).
- **Pending Integration Dependencies:**
  - Member 5 `birthdayJob.js` (schema & `jobManager` contract ready in `07_create_job_observability_and_birthday_guard.sql` and `docs/architecture/scheduled-jobs-observability-review.md`).

