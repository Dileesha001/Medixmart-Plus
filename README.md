# Medixmart Plus

Medixmart Plus is a pharmacy management system for MedixMart Pharmacy. It uses a single Flutter application for Windows and Android, backed by a Node.js/Express REST API and PostgreSQL 17.

The system covers staff authentication and RBAC, medicines and categories, suppliers and batch-based inventory, FEFO billing and POS receipts, customer credit and repayments, 7-month expiry and low-stock alerts, birthday notifications, live dashboards, reports, and system administration.

## Current status

**Milestone:** Sprint 4 — Week 7 complete (core backend in **Feature Freeze**; Week 8 on-premise deployment and remaining domain modules pending).

### Implemented
- **Backend API (`medixmart-backend/`):**
  - PostgreSQL 17 schema and migrations (`src/sql/01`–`09`), including harmonized core tables (`users`, `categories`, `medicines`, `suppliers`, `batches`, `customers`, `sales`, `sale_items`, `credit_payments`, `alerts`, `job_execution_logs`, `customer_message_logs`, `pharmacy_settings`, `admin_audit_logs`), SQL alert functions/triggers, and composite performance indexes.
  - Mounted REST routes: `/api/health`, `/api/auth`, `/api/users`, `/api/categories`, `/api/medicines`, `/api/sales`, `/api/alerts`, `/api/jobs`, and `/api/admin`.
  - Security and reliability: `bcrypt` password hashing, 8-hour JWT with `token_version` session revocation, Admin/Pharmacist RBAC, last-admin lockout guard, `helmet` security headers, login rate limiting, production `/api/test/*` guard, pessimistic `FOR UPDATE` locking with FEFO allocation and atomic rollback on POS sales, and daily 06:00 expiry alert scheduling with startup catch-up.
  - **Guarded integration suites** under `medixmart-backend/tests/integration/`.
- **Flutter client (`medixmart_app/`):**
  - Initialized for Windows, Android, and Web using `provider`, shared `ApiClient`, `flutter_secure_storage`, LAN server configuration, and the Medixmart design system.
  - Live, API-wired screens: **Login & Auth Gate**, **Live Dashboard** (7-day sales chart, KPIs, alert preview, inventory watchlist, auto-refresh), **POS Checkout & Sales History** (with FEFO invoice receipt modal), **Medicines & Categories**, **Alerts Center**, and **Administration & Staff Security** (staff CRUD, password rotation, pharmacy settings, audit logs, LAN server config).
  - **10 unit test suites**, **7 widget test suites** under `medixmart_app/test/`, and desktop/mobile UAT screenshots in `docs/testing/uat/`.
- **Operations & backups (`scripts/backup/`):**
  - Automated `pg_dump` backup script ([backup.ps1](scripts/backup/backup.ps1)) with 30-day retention, restore verification script ([restore-rehearsal.ps1](scripts/backup/restore-rehearsal.ps1)), and recovery guide ([backup-and-restore-guide.md](docs/deployment/backup-and-restore-guide.md)).

### Pending / In Progress
- **Domain modules (DB schema ready; APIs & Flutter screens not yet implemented):**
  - Suppliers and batch/stock receiving (`/api/suppliers`, `/api/batches`, `Receive Batches` screen)
  - Customers, credit repayments, and scheduled birthday messaging (`/api/customers`, `/api/credit-payments`, `birthdayJob.js`, `Customers` screen)
  - Reports and CSV/Excel exports (`/api/reports`, `Reports` screen)
- **Week 8 release & handover:** On-premise pharmacy PC setup, Windows auto-start service, firewall/Wi-Fi LAN verification, release packaging (`deployment/windows/`, `deployment/android/`), legacy data import tooling (`scripts/data-import/`), Postman collections (`docs/testing/postman/`), user guide (`docs/user-guide/`), and operational handover (`docs/deployment/handover.md`).

## Repository layout

```text
Medixmart-Plus/
|-- medixmart-backend/   # Express REST API, FEFO/alert engines, scheduled jobs, SQL migrations, and integration tests
|-- medixmart_app/       # Shared Flutter client (Windows, Android, Web) with unit and widget tests
|-- docs/                # Project overview, API specs, architecture reviews, QA/UAT evidence, and sprint tracking
|-- scripts/             # PostgreSQL backup/restore rehearsal scripts and future legacy-data import tooling
|-- deployment/          # Windows server/app and Android release packaging (pending Week 8)
|-- temp-docs/           # Original community project proposal, blueprint, and six-member task tables
`-- README.md
```

## Quick start

### 1. Backend (`medixmart-backend/`)
Prerequisites: **Node.js v24+**, **npm v11+**, and **PostgreSQL 17**.

```bash
cd medixmart-backend
npm install
cp .env.example .env
# Edit .env with your PostgreSQL credentials and JWT_SECRET

# Apply SQL schema migrations (01–09) and seed the initial admin user
node src/sql/init_db.js
node src/sql/seed_admin.js

# Run development server (binds to 0.0.0.0:3000)
npm run dev

# Run database-independent unit tests
npm run test:unit

# For the guarded PostgreSQL suite, follow medixmart-backend/README.md section 3.5 first.
# npm test  # units and integration, after disposable database setup
```

See [medixmart-backend/README.md](medixmart-backend/README.md) for detailed environment variables and health-check instructions.

### 2. Flutter client (`medixmart_app/`)
Prerequisites: **Flutter SDK** (Dart `>=3.2.0 <4.0.0`).

```bash
cd medixmart_app
flutter pub get

# Run unit and widget tests
flutter test

# Run on Windows desktop (or specify -d android / -d chrome)
flutter run -d windows
```

Configure the backend host URL from the **Server Connection** settings on the Login or Administration screen (defaults: `127.0.0.1:3000` on Windows, `10.0.2.2:3000` on Android emulator, or your pharmacy host's LAN IP on physical devices).

## Documentation

- **Overview & structure:** [Project overview](docs/project-overview.md) | [Folder guide](docs/folder-structure.md)
- **API & client integration:** [API conventions](docs/api/conventions.md) | [Flutter integration guide](docs/api/flutter-integration-guide.md) | [Flutter auth guide](docs/api/flutter-auth-integration.md)
- **Architecture reviews:** [Sale concurrency & FEFO](docs/architecture/sale-transaction-concurrency-review.md) | [Scheduled jobs & observability](docs/architecture/scheduled-jobs-observability-review.md)
- **Operations:** [Backup & restore guide](docs/deployment/backup-and-restore-guide.md)
- **Project management:** [Member 1 task list](docs/project-management/member-1-tasklist.md) | [Feature freeze & triage](docs/project-management/feature-freeze-and-triage.md) | [Backend PR checklist](docs/project-management/backend-pr-checklist.md)
