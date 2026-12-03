
# Member 1: System Architect & Backend Lead — Master Task List

**Role:** System Architect & Backend Lead  
**Scope:** Express.js Backend, PostgreSQL Database, Security & RBAC, Scheduled Jobs, API Contracts, System Integration, and On-Premise Pharmacy Deployment.  
**Baseline Reference:** [Six Member Task Table](../../temp-docs/medixmart_plus_six_member_task_tables.pdf) & [Member 1 Foundation Document](member-1-foundation.md).

---

## Executive Summary & Ownership Boundaries

As Member 1, your core mission is to establish and protect the architectural backbone of Medixmart Plus. While other members build individual domain slices (Inventory, Sales/POS, Customers/Messaging, QA/Reporting), Member 1 owns:
1. **Express & Database Foundation:** Connection pooling, configuration loading, health checks, centralized async error handling, and safe logging.
2. **Security & Session Lifecycle:** Bcrypt hashing, 8-hour JWT issuance, Bearer authentication middleware, Admin/Pharmacist RBAC, session invalidation, and password updates.
3. **API Architecture & Contracts:** Shared response envelopes, error standardization, CORS, pagination standards, and the Flutter API integration guide.
4. **Automated Business Logic & Alert Engines:** Database/service level 7-month expiry alert calculation (`generate_expiry_alerts()`), low-stock threshold triggers, and automated cron/startup jobs.
5. **Concurrency & Integrity Reviews:** Ensuring sale batch deductions use row locks (`FOR UPDATE`), run in single atomic transactions, adhere to Expiry-First (FEFO) order, and coordinate with credit updates.
6. **Deployment, Backup & Handover:** Packaging the backend as an auto-starting Windows service on the pharmacy host computer, securing local Wi-Fi connectivity for Flutter desktop/mobile clients, automated `pg_dump` backups, restore verification, and final credential handover.

```mermaid
flowchart TD
    subgraph Member1_Core ["Member 1: Architecture & Backend Lead"]
        CFG["Config & DB Pool\n(PostgreSQL 17)"]
        AUTH["Auth & RBAC\n(JWT + bcrypt)"]
        ERR["Centralized Error &\nAsync Middleware"]
        JOBS["Alert & Scheduler Engine\n(Expiry & Low Stock)"]
        DEPLOY["Deployment & Backup\n(Windows Service + pg_dump)"]
    end

    subgraph CrossMember_Coordination ["Cross-Member Integrations"]
        M2["Member 2 (Frontend Lead)\nAuth UI, API Guide, CORS"]
        M3["Member 3 (Inventory Lead)\nSchema, Batches, Alerts"]
        M4["Member 4 (POS & Sales Lead)\nRow Locks, FEFO, Transactions"]
        M5["Member 5 (Customers/Messaging)\nBirthday Jobs, Credit API"]
        M6["Member 6 (QA & Reports Lead)\nTests, Backup Rehearsal, Handover"]
    end

    CFG --> AUTH --> ERR
    AUTH <--> M2
    CFG <--> M3
    ERR <--> M4
    JOBS <--> M3
    JOBS <--> M5
    DEPLOY <--> M6
```

---

## Status Legend
- [x] **Completed:** Verified and implemented.
- [ ] **Ready for Implementation / In Progress:** Dependencies met or active.
- [ ] **Blocked / Awaiting Sprint:** Dependent on prerequisite member deliverables.
- `(+)` **Proposal-Gap Task:** Critical capability identified during blueprint gap analysis.

---

## Sprint 1: Foundation, Architecture & Authentication (Weeks 1 – 2)

### Week 1: Backend Foundation & Architecture Alignment
*Target Milestone: Express initialized, DB connected via pool, and API conventions locked across all 6 members.*

- [x] **M1-W1-00: Pre-requisite Environment Setup** *(Completed in [member-1-foundation.md](member-1-foundation.md))*
  - [x] Verified Git (2.55/2.56), Node.js (v24/v26), npm (11.19/11.20), PostgreSQL 17.11, and pgAdmin 4.
  - [x] Development credentials secured with DPAPI in `secrets/postgres-development.xml`.
  - [x] Confirmed folder structure and directories in `medixmart-backend/src/`.

- [x] **M1-W1-01: Bootstrap Express and Configuration**
  - **Deliverable:** Initialized Node.js backend package in [`medixmart-backend/`](../../medixmart-backend/).
  - **Action Items:**
    - [x] Initialize `package.json` with scripts (`dev`, `start`, `test`).
    - [x] Install core dependencies: `express`, `pg`, `dotenv`, `cors`, `helmet`, `bcrypt`, `jsonwebtoken`, `node-cron`, and `supertest`.
    - [x] Create `src/config/environment.js` with strict startup validation for required `.env` variables (`PORT`, `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `JWT_SECRET`).
    - [x] Create tracked `.env.example` and ensure `.env` is Git-ignored.
    - [x] Create PostgreSQL connection pool in `src/config/db.js` using application credentials with health test & graceful pool shutdown.
    - [x] Implement `/api/health` checking HTTP availability and database connectivity (`SELECT NOW()`).
  - **Dependencies:** M3 base schema connection.
  - **Verification:** Verified `GET /api/health` returns `200 OK` with database status `healthy` and PostgreSQL time (`SELECT NOW()`). Verified via integration test `tests/integration/run_health_test.js`.

- [x] **M1-W1-02: Agree Architecture and API Conventions**
  - **Deliverable:** Published API convention standard in [`docs/api/conventions.md`](../api/conventions.md) and response utility in [`medixmart-backend/src/utils/response.js`](../../medixmart-backend/src/utils/response.js).
  - **Action Items:**
    - [x] Document local-server deployment topology (Windows host server + Wi-Fi LAN clients).
    - [x] Establish standardized JSON envelope (`success`, `data`, `meta`, `error` with `code`, `message`, `details`).
    - [x] Define HTTP status code usage (200, 201, 204, 400, 401, 403, 404, 409, 422, 429, 500, 503).
    - [x] Agree monetary precision (`NUMERIC(10,2)`, 2-decimal half-up rounding), Expiry-First (FEFO) naming, and timezone rules (`Asia/Colombo`, UTC+05:30).
    - [x] Document RBAC matrix (`Admin` vs `Pharmacist`) and endpoint ownership across all six members.
    - [x] Implement standardized response builders in `src/utils/response.js` and connect to `src/app.js`.
  - **Dependencies:** All members.
  - **Verification:** Signed off and published in [`docs/api/conventions.md`](../api/conventions.md); verified via automated 404/health tests.

- [x] **M1-W1-03: Establish Integration and Review Process**
  - **Deliverable:** Git workflow and backend PR checklist in [`docs/project-management/backend-pr-checklist.md`](backend-pr-checklist.md), template in [`.github/PULL_REQUEST_TEMPLATE.md`](../../.github/PULL_REQUEST_TEMPLATE.md), and onboarding guide in [`medixmart-backend/README.md`](../../medixmart-backend/README.md).
  - **Action Items:**
    - [x] Establish branching model (`main`, `dev`, `feature/*`).
    - [x] Create backend PR review guidelines (parameterized SQL, transaction safety, error handling, no hardcoded secrets).
    - [x] Write local developer onboarding guide in `medixmart-backend/README.md`.
    - [x] Create standardized GitHub PR template `.github/PULL_REQUEST_TEMPLATE.md`.
  - **Dependencies:** M6 repository setup.
  - **Verification:** PR template in place; verified with `git status` that `.env` and development secrets are excluded from Git commits.

---

### Week 2: Authentication, Authorization & Client Handshake
*Target Milestone: Secure login, 8-hour JWTs, Admin/Pharmacist role enforcement, and Flutter AuthProvider connection.*

- [x] **M1-W2-01: Implement Login and Admin Seed**
  - **Deliverable:** Working `/api/auth/login` endpoint and idempotent admin seeding script.
  - **Action Items:**
    - [x] Coordinate `users` table schema with Member 3 in [`src/sql/01_create_users_table.sql`](../../medixmart-backend/src/sql/01_create_users_table.sql) (`id`, `username`, `password_hash`, `role`, `is_active`, `created_at`, `updated_at`).
    - [x] Write idempotent seed script [`src/sql/seed_admin.js`](../../medixmart-backend/src/sql/seed_admin.js) hashing initial admin password with bcrypt (cost factor >= 10).
    - [x] Implement login controller in [`src/controllers/auth.controller.js`](../../medixmart-backend/src/controllers/auth.controller.js): validate inputs, look up active user via parameterized SQL, verify hash with `bcrypt.compare`.
    - [x] Issue signed JWT containing `{ sub: user.id, username, role }` with 8-hour expiration.
    - [x] Reject inactive/disabled accounts with specific `403 Account Disabled` response (`AUTH_ACCOUNT_DISABLED`).
    - [x] Wire up authentication routes in [`src/routes/auth.routes.js`](../../medixmart-backend/src/routes/auth.routes.js) mounted at `/api/auth`.
  - **Dependencies:** M3 `users` table.
  - **Verification:** Verified via [`tests/integration/run_auth_test.js`](../../medixmart-backend/tests/integration/run_auth_test.js): valid credentials return 200 with 8h JWT; invalid password/user returns 401; disabled accounts return 403; empty inputs return 400.

- [x] **M1-W2-02: Protect Routes and Roles (+)**
  - **Deliverable:** Bearer token authentication and RBAC middleware in [`src/middleware/auth.js`](../../medixmart-backend/src/middleware/auth.js) and [`src/middleware/roles.js`](../../medixmart-backend/src/middleware/roles.js).
  - **Action Items:**
    - [x] Create `src/middleware/auth.js` extracting and verifying Bearer tokens, rejecting missing, expired, and tampered tokens, and checking active user DB status.
    - [x] Handle missing tokens (`AUTH_MISSING_TOKEN`, 401), malformed/invalid tokens (`AUTH_INVALID_TOKEN`, 401), and expired tokens (`AUTH_EXPIRED_TOKEN`, 401).
    - [x] Create `src/middleware/roles.js` supporting role authorization (`requireRole('admin')`, `requireRole('admin', 'pharmacist')`), returning 403 `AUTH_FORBIDDEN_ROLE` on unauthorized attempts.
    - [x] Expose protected session verification endpoint `GET /api/auth/me` and role-restricted routes.
  - **Dependencies:** M1-W2-01.
  - **Verification:** Verified via [`tests/integration/run_rbac_test.js`](../../medixmart-backend/tests/integration/run_rbac_test.js): missing/invalid/expired tokens return 401; Pharmacist blocked from admin route (403); Admin and Pharmacist permitted on authorized routes (200).

- [x] **M1-W2-03: Integrate Login with Flutter**
  - **Deliverable:** Working authentication loop specification in [`docs/api/flutter-auth-integration.md`](../api/flutter-auth-integration.md) and server logout endpoint `POST /api/auth/logout`.
  - **Action Items:**
    - [x] Provide exact login request/response JSON schema, headers, and working curl/Dart examples for Member 2.
    - [x] Provide complete Dart `AuthService` and `AuthProvider` implementations with `flutter_secure_storage` token persistence and automatic session restoration.
    - [x] Implement server logout endpoint `POST /api/auth/logout` and define client session invalidation strategy (token deletion + redirect).
    - [x] Define global 401 interceptor behavior and Android LAN cleartext traffic requirements.
  - **Dependencies:** M2 login screen; M6 QA test cases.
  - **Verification:** Published [`docs/api/flutter-auth-integration.md`](../api/flutter-auth-integration.md); verified `POST /api/auth/logout` via integration test `tests/integration/run_rbac_test.js`.

---

## Sprint 2: Standardization, Security Lifecycle & Cross-Team API Reviews (Weeks 3 – 4)

### Week 3: Error Standardization, Security Gaps & Inventory API Review
*Target Milestone: Bulletproof error handling, password reset lifecycle, and merged inventory endpoints.*

- [x] **M1-W3-01: Standardize Errors and Async Handling**
  - **Deliverable:** Centralized error classes in [`src/utils/errors.js`](../../medixmart-backend/src/utils/errors.js), 404 handler in [`src/middleware/notFound.js`](../../medixmart-backend/src/middleware/notFound.js), and global error middleware in [`src/middleware/error.js`](../../medixmart-backend/src/middleware/error.js).
  - **Action Items:**
    - [x] Implement `asyncHandler` wrapper (`src/utils/asyncHandler.js`) to catch rejected promises without repetitive try/catch.
    - [x] Create custom application error classes (`AppError`, `ValidationError`, `NotFoundError`, `UnauthorizedError`, `ForbiddenError`, `ConflictError`, `DatabaseError`).
    - [x] Implement global 4-argument Express error handler:
      - [x] Map PostgreSQL error codes (`23505` unique violation to 409 `DUPLICATE_ENTRY`, `23503` FK to 409 `FOREIGN_KEY_VIOLATION`, `23502` not-null to 400 `MISSING_REQUIRED_FIELD`, `22P02` to 400 `INVALID_INPUT_FORMAT`).
      - [x] Handle body-parser JSON syntax errors (400 `MALFORMED_JSON`) and JWT signature/expiry errors.
      - [x] Strip stack traces, SQL internals, and database passwords from production responses.
    - [x] Implement dedicated 404 handler for unrecognized routes (`ROUTE_NOT_FOUND`).
  - **Dependencies:** Week 1 API contracts.
  - **Verification:** Verified via [`tests/integration/run_error_test.js`](../../medixmart-backend/tests/integration/run_error_test.js): 404 routes, malformed JSON, AppError subclasses, PostgreSQL unique collisions, and production error masking all pass assertions.

- [x] **M1-W3-02: Review and Stabilize Inventory APIs**
  - **Deliverable:** Stabilized relational schema in [`src/sql/02_create_inventory_tables.sql`](../../medixmart-backend/src/sql/02_create_inventory_tables.sql), categories endpoints in [`src/controllers/category.controller.js`](../../medixmart-backend/src/controllers/category.controller.js), and medicines CRUD in [`src/controllers/medicine.controller.js`](../../medixmart-backend/src/controllers/medicine.controller.js).
  - **Action Items:**
    - [x] Review and establish `categories` and `medicines` relational schema with non-negative constraints (`CHECK >= 0`), unique constraints, and indexes.
    - [x] Implement `GET /api/categories` and `POST /api/categories` with duplicate name detection (409 `DUPLICATE_ENTRY`).
    - [x] Implement `GET /api/medicines` with ILIKE search, category filtering, sort whitelisting, and standard pagination.
    - [x] Implement `POST /api/medicines` and `PUT /api/medicines/:id` verifying category existence and unique name+strength combinations.
    - [x] Enforce parameterized SQL `$1, $2` and connection release across all queries.
    - [x] Implement safe medicine soft-deactivation (`PATCH /api/medicines/:id/deactivate`) setting `is_active = false` without breaking sales history foreign keys.
    - [x] Enforce RBAC matrix: Pharmacist allowed read-only access (200), Admin allowed mutation access (403 on unauthorized calls).
  - **Dependencies:** M3 inventory API contracts.
  - **Verification:** Verified via [`tests/integration/run_inventory_test.js`](../../medixmart-backend/tests/integration/run_inventory_test.js): Category and medicine CRUD, uniqueness constraints, RBAC guards, pagination, and soft-deactivation pass 12/12 assertions.

- [x] **M1-W3-03: Close Security Lifecycle Gaps (+)**
  - **Deliverable:** Password change endpoint and session invalidation rules in [`src/controllers/auth.controller.js`](../../medixmart-backend/src/controllers/auth.controller.js), [`src/middleware/auth.js`](../../medixmart-backend/src/middleware/auth.js), and user management controller [`src/controllers/user.controller.js`](../../medixmart-backend/src/controllers/user.controller.js).
  - **Action Items:**
    - [x] Create migration [`src/sql/03_add_user_security_fields.sql`](../../medixmart-backend/src/sql/03_add_user_security_fields.sql) adding `token_version` and `password_changed_at`.
    - [x] Implement `PUT /api/auth/change-password` requiring current password verification, length checks (min 8 characters), and confirmation matching before saving bcrypt hash.
    - [x] Implement token version increment on credential rotation and enforce session invalidation in `src/middleware/auth.js` (rejecting stale tokens with 401 `AUTH_SESSION_REVOKED`).
    - [x] Build administrative user management endpoints (`PATCH /api/users/:id/status`, `PATCH /api/users/:id/role`) with self-lockout prevention (blocking deactivation or demotion of the last remaining active Administrator account with 403 `AUTH_LAST_ADMIN_PROTECTED`).
    - [x] Terminate sessions immediately when an account is disabled.
  - **Dependencies:** M2 Auth UI; M6 QA.
  - **Verification:** Verified via [`tests/integration/run_security_lifecycle_test.js`](../../medixmart-backend/tests/integration/run_security_lifecycle_test.js): Password rotation, session invalidation, old token rejection, new password login, and last-admin lockout guards all pass 10/10 assertions.

---

### Week 4: Client Connectivity, Integration Guides & Schema Harmonization
*Target Milestone: Seamless Windows/Android LAN connectivity, shared API guide, and unified backend contracts.*

- [x] **M1-W4-01: Enable Client/Server Connectivity**
  - **Deliverable:** Cross-device network access configuration in [`src/server.js`](../../medixmart-backend/src/server.js), [`src/app.js`](../../medixmart-backend/src/app.js), and [`src/config/environment.js`](../../medixmart-backend/src/config/environment.js).
  - **Action Items:**
    - [x] Configure `cors` middleware with configurable allowed origins (supporting Flutter web localhost dev ports, local desktop, curl/Dio mobile clients with no origin header, and local private LAN subnets `192.168.x.x`, `172.x.x.x`, `10.x.x.x`).
    - [x] Set Helmet `Cross-Origin-Resource-Policy` to `cross-origin` to ensure static assets and API calls are not blocked across web origins.
    - [x] Bind Express server to `0.0.0.0` (all network interfaces) via configurable `HOST` environment variable.
    - [x] Enumerate and display all active IPv4 interfaces and Android Emulator loopback alias (`10.0.2.2`) during server boot.
    - [x] Validate connectivity across local loopback (`127.0.0.1`), external LAN interface (`192.168.56.1` / Wi-Fi), and browser preflight `OPTIONS`.
  - **Dependencies:** M2 desktop/mobile client shells.
  - **Verification:** Verified via [`tests/integration/run_connectivity_test.js`](../../medixmart-backend/tests/integration/run_connectivity_test.js): Loopback, LAN socket binding, Flutter Web preflight, LAN CORS preflight, native client headers, and Helmet CORP all pass 6/6 assertions.

- [x] **M1-W4-02: Publish Flutter API Integration Guide**
  - **Deliverable:** Master integration guide in [`docs/api/flutter-integration-guide.md`](../api/flutter-integration-guide.md).
  - **Action Items:**
    - [x] Document system topology (single Windows pharmacy host PC, LAN loopback, and Wi-Fi subnets).
    - [x] Document standard request headers (`Authorization: Bearer <jwt>`, `Content-Type: application/json`, `Accept: application/json`) and standardized JSON envelopes (success, paginated, error).
    - [x] Provide complete Dart `ApiConfig` multi-platform host resolver (Windows loopback `127.0.0.1`, Android emulator `10.0.2.2`, physical device LAN IP, and Flutter Web).
    - [x] Provide complete Dart network layer (`ApiException`, `ApiErrorDetail`, and `ApiClient` using `package:http`) with connection timeouts, Bearer token injection, and automatic session revocation callback on 401.
    - [x] Provide exact JSON request/response schemas for Auth, Password Rotation, Categories, Medicines & Soft-Deactivation, User Management with Admin Self-Lockout safeguards, and System Health.
    - [x] Document common pitfalls: Android `CleartextTraffic` permission, Windows Firewall port 3000 rules, and FEFO 7-month expiry standard.
  - **Dependencies:** M2 API service.
  - **Verification:** Published [`docs/api/flutter-integration-guide.md`](../api/flutter-integration-guide.md); verified compatibility against active `medixmart_app` architecture and backend routes.

- [x] **M1-W4-03: Resolve Integration and Schema Issues**
  - **Deliverable:** Multi-member schema and transaction harmonization in [`src/sql/04_create_harmonized_core_schema.sql`](../../medixmart-backend/src/sql/04_create_harmonized_core_schema.sql).
  - **Action Items:**
    - [x] Coordinate relational schema across Member 3 (Suppliers & Batches), Member 4 (Sales & Sale Items), and Member 5 (Customers & Credit Payments).
    - [x] Standardize currency types (`NUMERIC(10, 2)`), timestamps (`TIMESTAMP WITH TIME ZONE`), and foreign key cascade rules (`ON DELETE RESTRICT` across relational entities to preserve audit integrity).
    - [x] Build composite index on `(medicine_id, expiry_date, current_quantity)` for zero-latency FEFO batch allocation.
    - [x] Create centralized `alerts` table supporting M3/M4 background alert engines (`expiry_warning`, `expired`, `low_stock`, `credit_overdue`, `birthday`).
    - [x] Execute end-to-end multi-entity database flow in [`tests/integration/run_schema_harmonization_test.js`](../../medixmart-backend/tests/integration/run_schema_harmonization_test.js): supplier registration -> batch receipt -> customer creation -> atomic POS credit sale with FEFO batch deduction -> customer debt repayment -> alert creation & resolution -> constraint violation checks.
  - **Dependencies:** M3, M4, M5 backend PRs.
  - **Verification:** Verified via [`tests/integration/run_schema_harmonization_test.js`](../../medixmart-backend/tests/integration/run_schema_harmonization_test.js): 9/9 assertions pass with complete relational integrity and zero type mismatches.

---

## Sprint 3: Alert Engines, Concurrency & Administration (Weeks 5 – 6)

### Week 5: Expiry Alerts & POS Transaction Review
*Target Milestone: Automated 7-month expiry alert calculation, background scheduler, and concurrency-safe POS locking.*

- [x] **M1-W5-01: Implement Expiry-Alert SQL Engine**
  - **Deliverable:** Stored procedure in [`src/sql/05_create_expiry_alert_function.sql`](../../medixmart-backend/src/sql/05_create_expiry_alert_function.sql), [`src/sql/functions/generate_expiry_alerts.sql`](../../medixmart-backend/src/sql/functions/generate_expiry_alerts.sql), service layer in [`src/services/alert.service.js`](../../medixmart-backend/src/services/alert.service.js), and REST API endpoints in [`src/routes/alert.routes.js`](../../medixmart-backend/src/routes/alert.routes.js).
  - **Action Items:**
    - [x] Write SQL stored procedure `generate_expiry_alerts(p_months_ahead INT DEFAULT 7)`.
    - [x] Categorize qualifying batches into **Expired** (`expiry_date < CURRENT_DATE`, severity `danger`) and **Expiring Soon / Return Window** (`CURRENT_DATE <= expiry_date <= CURRENT_DATE + 7 months`, severity `warning`).
    - [x] Enforce strict idempotency: prevent duplicate active alerts for the same batch ID and alert type.
    - [x] Implement automatic resolution for alerts when batch stock is depleted (`current_quantity = 0`) or marked inactive (`is_active = FALSE`).
    - [x] Implement graduation: auto-resolve old `expiry_warning` alerts and create new `expired` alerts when time passes.
    - [x] Provide REST API endpoints (`GET /api/alerts`, `GET /api/alerts/summary`, `PATCH /api/alerts/:id/resolve`, and Admin `POST /api/alerts/generate-expiry`).
  - **Dependencies:** M3 batch schema.
  - **Verification:** Verified via [`tests/integration/run_expiry_engine_test.js`](../../medixmart-backend/tests/integration/run_expiry_engine_test.js): Stored procedure execution, idempotency, auto-resolution, alert graduation, and REST RBAC pass 7/7 assertions. All 9 test suites pass without regression.

- [x] **M1-W5-02: Schedule Expiry Checks**
  - **Deliverable:** Automated cron job with startup catch-up in [`src/jobs/expiryJob.js`](../../medixmart-backend/src/jobs/expiryJob.js) integrated into [`src/server.js`](../../medixmart-backend/src/server.js).
  - **Action Items:**
    - [x] Schedule daily execution at 06:00 using `node-cron` with configurable timezone (e.g., `Asia/Colombo` from `config.business.timezone`).
    - [x] Implement automatic catch-up check during server startup (`runOnStartup`) to handle downtime during scheduled 06:00 window.
    - [x] Implement atomic in-memory concurrency execution lock preventing overlapping background runs.
    - [x] Structured audit logging: records checked, alerts created, execution time, errors without leaking sensitive connection details.
    - [x] Lifecycle methods: `start()`, `stop()`, `triggerNow()`, and `getStatus()`.
  - **Dependencies:** M1-W5-01.
  - **Verification:** Verified via [`tests/integration/run_expiry_job_test.js`](../../medixmart-backend/tests/integration/run_expiry_job_test.js): Startup catch-up trigger, manual trigger, concurrency locking, and clean shutdown pass 5/5 assertions. All 10 backend test suites pass.

- [x] **M1-W5-03: Review Sale Locking and Rollback**
  - **Deliverable:** Canonical sales transaction engine in [`src/services/sale.service.js`](../../medixmart-backend/src/services/sale.service.js), POS controller in [`src/controllers/sale.controller.js`](../../medixmart-backend/src/controllers/sale.controller.js), endpoints in [`src/routes/sale.routes.js`](../../medixmart-backend/src/routes/sale.routes.js), and concurrency review document in [`docs/architecture/sale-transaction-concurrency-review.md`](../architecture/sale-transaction-concurrency-review.md).
  - **Action Items:**
    - [x] Review and establish `POST /api/sales` transaction boundaries using dedicated client (`db.getClient()`) with explicit `BEGIN`, `COMMIT`, `ROLLBACK`, and `finally { client.release() }`.
    - [x] Enforce pessimistic row-level locking on batches: `SELECT ... FROM batches WHERE ... FOR UPDATE` with deterministic ordering by `medicine_id` to prevent deadlock conditions (`40P01`).
    - [x] Enforce strict Expiry-First (FEFO) allocation: batches ordered by `expiry_date ASC, id ASC`, excluding expired batches (`expiry_date < CURRENT_DATE`).
    - [x] Verify atomic customer credit update in the exact same transaction, validating credit limits and preventing unbounded debt.
    - [x] Guarantee comprehensive `ROLLBACK` on any error (stock shortages, credit limit violations, expired batch requests), preventing partial deductions or orphaned records.
  - **Dependencies:** M4 sales engine; M6 QA concurrency test harness.
  - **Verification:** Verified via [`tests/integration/run_sale_concurrency_test.js`](../../medixmart-backend/tests/integration/run_sale_concurrency_test.js): FEFO multi-batch allocation, credit limit enforcement with complete rollback, 5-way simultaneous race condition competing for 10 units with zero overselling, expired batch rejection, and sale detail retrieval pass 7/7 assertions. All 11 test suites pass with 100% green.

---

### Week 6: Low-Stock Alerts, Job Observability & Admin APIs
*Target Milestone: Real-time low-stock alerts, background job verification, and administrative user/settings endpoints.*

- [x] **M1-W6-01: Generate Low-Stock Alerts After Sales**
  - **Deliverable:** Post-sale low-stock calculation SQL engine and triggers in [`src/sql/06_create_low_stock_alert_function.sql`](../../medixmart-backend/src/sql/06_create_low_stock_alert_function.sql), service integration in [`src/services/alert.service.js`](../../medixmart-backend/src/services/alert.service.js), and admin scan endpoint `POST /api/alerts/generate-low-stock` in [`src/routes/alert.routes.js`](../../medixmart-backend/src/routes/alert.routes.js).
  - **Action Items:**
    - [x] Implement stored procedure `check_low_stock(p_medicine_id)` and database triggers (`trg_check_low_stock_after_batch_change`, `trg_check_low_stock_after_medicine_change`) executing atomically inside sales/batch transactions.
    - [x] Calculate available stock: `SUM(current_quantity)` across all non-expired (`expiry_date >= CURRENT_DATE`), active, sellable batches.
    - [x] Compare total available stock with `medicines.reorder_level`.
    - [x] If `total_stock <= reorder_level`, create a single idempotent active `low_stock` alert (`warning` when > 0, escalating in-place to `danger` Out of Stock when = 0).
    - [x] Implement automatic resolution (`is_resolved = TRUE`, `resolved_at`) when replenishment raises sellable stock above `reorder_level` or when medicine is deactivated.
  - **Dependencies:** M4 sales engine; M3 alerts table.
  - **Verification:** Verified via [`tests/integration/run_low_stock_alert_test.js`](../../medixmart-backend/tests/integration/run_low_stock_alert_test.js): Post-sale low-stock creation, idempotent escalation to Out-of-Stock, transaction rollback safety, expired batch exclusion, auto-resolution on replenishment, and Admin RBAC pass 7/7 assertions.

- [x] **M1-W6-02: Verify Scheduled Jobs and Observability**
  - **Deliverable:** Central job registry & observability in [`src/jobs/index.js`](../../medixmart-backend/src/jobs/index.js), audit & duplicate-greeting guard migration in [`src/sql/07_create_job_observability_and_birthday_guard.sql`](../../medixmart-backend/src/sql/07_create_job_observability_and_birthday_guard.sql), production `/api/test/*` guard in [`src/middleware/devOnly.js`](../../medixmart-backend/src/middleware/devOnly.js), Admin status endpoint `GET /api/jobs/status` in [`src/routes/job.routes.js`](../../medixmart-backend/src/routes/job.routes.js), upgraded graceful shutdown in [`src/server.js`](../../medixmart-backend/src/server.js), and architectural review in [`docs/architecture/scheduled-jobs-observability-review.md`](../architecture/scheduled-jobs-observability-review.md).
  - **Action Items:**
    - [x] Establish central `jobManager` lifecycle registry (`startAll`, `stopAll`, `waitForIdle`, `getObservabilityReport`) and `job_execution_logs` audit table for `expiryJob` and Member 5's `birthdayJob`.
    - [x] Enforce database-level duplicate messaging prevention via `customer_message_logs` (`UNIQUE (customer_id, message_type, sent_date)`) so a customer never receives two birthday greetings on the same date.
    - [x] Block development/test endpoints (`/api/test/*`, including `/api/test/send-birthday`) in production mode (`NODE_ENV=production`) via `devOnly` middleware (`403 DEV_ENDPOINT_DISABLED`).
    - [x] Upgrade graceful shutdown handler (`SIGTERM`, `SIGINT`): idempotent guard, pause scheduled jobs, stop accepting new HTTP requests, drain in-flight background jobs (`waitForIdle`), and drain database pool cleanly.
  - **Dependencies:** M5 birthday messaging service.
  - **Verification:** Verified via [`tests/integration/run_jobs_observability_test.js`](../../medixmart-backend/tests/integration/run_jobs_observability_test.js): Admin `GET /api/jobs/status`, `job_execution_logs` persistence, production `/api/test/*` blocking, same-day duplicate birthday constraint (`23505`), and graceful shutdown drain pass 5/5 assertions.

- [x] **M1-W6-03: Implement Basic Administration APIs (+)**
  - **Deliverable:** Administrative user management, system settings, and audit log endpoints in [`src/controllers/adminController.js`](../../medixmart-backend/src/controllers/adminController.js), routes in [`src/routes/admin.routes.js`](../../medixmart-backend/src/routes/admin.routes.js), and schema migration [`src/sql/08_create_admin_settings_and_audit_logs.sql`](../../medixmart-backend/src/sql/08_create_admin_settings_and_audit_logs.sql).
  - **Action Items:**
    - [x] Implement `GET /api/admin/users`, `POST /api/admin/users`, `PUT /api/admin/users/:id`, and `PATCH /api/admin/users/:id/disable` with bcrypt password hashing, `token_version` invalidation, and `password_hash` exclusion.
    - [x] Enforce business constraint: prevent disabling or demoting the final usable active Administrator (`403 AUTH_LAST_ADMIN_PROTECTED`).
    - [x] Implement `GET /api/admin/settings` and `PUT /api/admin/settings` (pharmacy metadata, `default_reorder_level`, `expiry_alert_months`, `currency_code`).
    - [x] Record all administrative actions in `admin_audit_logs` (`GET /api/admin/audit-logs`), explicitly stripping passwords, hashes, and token secrets.
  - **Dependencies:** M2 admin screen; M6 QA.
  - **Verification:** Verified via [`tests/integration/run_admin_api_test.js`](../../medixmart-backend/tests/integration/run_admin_api_test.js): Admin user CRUD, session revocation on disable, last-admin self-lockout protection, settings validation, audit log sanitization, and Pharmacist RBAC block (403) pass 6/6 assertions. All 14 backend test suites pass.

---

## Sprint 4: Hardening, Deployment & Handover (Weeks 7 – 8)

### Week 7: Security Hardening, Performance Tuning & Backup Automation
*Target Milestone: Production security headers, query indexing, zero high vulnerabilities, and automated backup/restore scripts.*

- [x] **M1-W7-01: Freeze Features and Triage Fixes**
  - **Deliverable:** Feature freeze enforcement, codebase hygiene cleanup, and triage register in [`docs/project-management/feature-freeze-and-triage.md`](./feature-freeze-and-triage.md).
  - **Action Items:**
    - [x] Lock scope against non-essential feature creep entering Sprint 4 Release Candidate hardening.
    - [x] Audit `medixmart-backend/src/` for temporary debug endpoints, stray console logs, and `TODO`/`FIXME` markers; removed dead debug listener in [`src/config/db.js`](../../medixmart-backend/src/config/db.js) and verified `/api/test/*` is production-blocked.
    - [x] Establish P1–P4 defect triage matrix with Member 6; confirm 0 open P1/P2 backend defects.
  - **Dependencies:** All team members.
  - **Verification:** Clean codebase verified with 0 unresolved `TODO`/`FIXME` markers and all 14 backend integration test suites passing (`npm test`).

- [x] **M1-W7-02: Harden API and Tune Database**
  - **Deliverable:** Hardened HTTP security headers in [`src/app.js`](../../medixmart-backend/src/app.js), login brute-force rate limiter in [`src/middleware/rateLimit.js`](../../medixmart-backend/src/middleware/rateLimit.js), composite performance indexes in [`src/sql/09_create_performance_indexes.sql`](../../medixmart-backend/src/sql/09_create_performance_indexes.sql), and `npm audit` dependency remediation (`bcrypt@6.0.0`).
  - **Action Items:**
    - [x] Configure `helmet` middleware with strict CSP (`default-src 'self'`), HSTS (in production), `frameguard` (`deny`), `noSniff`, and `referrerPolicy` (`no-referrer`).
    - [x] Add `express-rate-limit` on `POST /api/auth/login` (max 5 failed attempts per minute per IP, returning `429 RATE_LIMIT_EXCEEDED`).
    - [x] Run `npm audit` and upgrade `bcrypt` to `6.0.0` + `npm audit fix`, eliminating all critical and high vulnerabilities (0 critical, 0 high).
    - [x] Run `EXPLAIN ANALYZE` on critical queries (medicine search `0.144ms`, FEFO batch allocation `0.033ms`, sales reporting `0.122ms`, active alerts `0.080ms`).
    - [x] Add composite indexes in `09_create_performance_indexes.sql` (`idx_batches_fefo_composite`, `idx_medicines_active_name`, `idx_medicines_lower_name_pattern`, `idx_sales_created_payment_status`, `idx_alerts_unresolved_severity_created`).
  - **Dependencies:** M3 database indexes; M6 load/QA tests.
  - **Verification:** Verified via [`tests/integration/run_hardening_tuning_test.js`](../../medixmart-backend/tests/integration/run_hardening_tuning_test.js): Helmet headers, 429 brute-force block on 6th failed login, and sub-millisecond `EXPLAIN ANALYZE` timings pass 4/4 assertions. All 15 backend test suites pass.

- [x] **M1-W7-03: Automate and Rehearse Database Backup**
  - **Deliverable:** Automated backup script [`scripts/backup/backup.ps1`](../../scripts/backup/backup.ps1), restore rehearsal script [`scripts/backup/restore-rehearsal.ps1`](../../scripts/backup/restore-rehearsal.ps1), and restore verification guide in [`docs/deployment/backup-and-restore-guide.md`](../deployment/backup-and-restore-guide.md).
  - **Action Items:**
    - [x] Write PowerShell backup script utilizing `pg_dump -Fc -Z 6` to create compressed, timestamped database dumps and validate archives with `pg_restore --list`.
    - [x] Store backup files outside the repository in `C:\ProgramData\MedixmartPlus\Backups` with restricted OS ACLs (`icacls` limited to `SYSTEM`, `Administrators`, and service user).
    - [x] Configure 30-day retention policy (`-RetentionDays 30`) pruning expired `.dump` files automatically.
    - [x] **Rehearse Restoration:** Executed `restore-rehearsal.ps1` restoring the live dump into `medixmart_test_restore`, verifying 100% row-count fidelity across all 11 core tables and `admin` credential integrity.
  - **Dependencies:** M6 restore checklist.
  - **Verification:** Rehearsal executed against PostgreSQL 17: backup archive (`78.36 KB`) restored cleanly into `medixmart_test_restore` with 11/11 matching table counts and verified admin integrity.

---

### Week 8: On-Premise Pharmacy Installation, LAN Configuration & Handover
*Target Milestone: Live deployment on pharmacy PC, Windows auto-start service, Wi-Fi connectivity, and operational sign-off.*

- [ ] **M1-W8-01: Install and Configure Local Server on Pharmacy PC**
  - **Deliverable:** Node.js, PostgreSQL 17, and production database configured on the pharmacy host computer.
  - **Action Items:**
    - Verify pharmacy PC hardware requirements (OS, storage, RAM, network interfaces).
    - Install Node.js (LTS) and PostgreSQL 17.
    - Create production database `medixmart_db` and dedicated restricted service user `medixmart_app`.
    - Apply reviewed SQL schema and initial seed data.
    - Generate fresh, secure production `.env` (rotating all development JWT secrets and passwords).
  - **Dependencies:** M3 finalized schema; M4/M5 legacy data import.
  - **Verification:** Server boots in production mode and responds to local health check.

- [ ] **M1-W8-02: Configure Startup, Firewall and LAN Access**
  - **Deliverable:** Unattended Windows background service and local network accessibility.
  - **Action Items:**
    - Configure backend to run as an automatic Windows Service (using NSSM, Windows Task Scheduler, or PM2 Windows Service).
    - Assign static local IP or reserved DHCP lease to the pharmacy host PC (e.g., `192.168.1.100`).
    - Configure Windows Defender Firewall rule allowing inbound TCP traffic only on the backend port (e.g., port 3000) from the local subnet.
    - Test client connectivity: verify Windows client (POS) and Android tablet connect over the pharmacy Wi-Fi.
    - Perform hard reboot test: restart PC and verify service auto-recovers without manual login.
  - **Dependencies:** M2 release installer & APK.
  - **Verification:** System survives full reboot; Flutter desktop and Android app connect immediately on Wi-Fi.

- [ ] **M1-W8-03: Complete Operational Handover**
  - **Deliverable:** Operational Runbook and Credential Transfer in `docs/deployment/handover.md`.
  - **Action Items:**
    - Deliver comprehensive documentation: daily backup verification, manual backup instructions, disaster recovery procedure, service start/stop commands.
    - Conduct secure credential handover with pharmacy owner (database passwords, admin user credentials, Wi-Fi requirements).
    - Support Member 6 with final User Acceptance Testing (UAT) sign-off.
    - Provide maintenance and warranty contact protocol.
  - **Dependencies:** M6 final UAT sign-off; M5 user training.
  - **Verification:** Pharmacy owner signs acceptance certificate; all operational documentation delivered.

---

## Complete Weekly Mapping & Cross-Member Matrix

| Week | Table Task Name | Primary Scope | Primary Collaborators | Key Deliverable Artifact |
| :---: | :--- | :--- | :--- | :--- |
| **W1** | Bootstrap Express & configuration | Core Express, pool, health check | M3 (Schema) | `src/config/db.js`, `server.js` |
| **W1** | Agree architecture & API conventions | Standards, envelopes, roles | All members | `docs/api/conventions.md` |
| **W1** | Establish integration & review process | Git workflow, PR template | M6 (Repository/QA) | `README.md`, PR checklist |
| **W2** | Implement login & admin seed | Bcrypt, JWT, admin seed | M3 (Users table) | `src/controllers/authController.js` |
| **W2** | Protect routes & roles (+) | Bearer middleware, RBAC | M1 (Self) | `src/middleware/auth.js` |
| **W2** | Integrate login with Flutter | Auth loop, token storage | M2 (Frontend), M6 (QA) | Flutter AuthProvider handshake |
| **W3** | Standardize errors & async handling | Centralized errors, safe masks | M1 (Self) | `src/middleware/error.js` |
| **W3** | Review & stabilize inventory APIs | Validation, safe SQL, PR review | M3 (Inventory) | Merged inventory routes |
| **W3** | Close security lifecycle gaps (+) | Password change, session rules | M2 (Auth UI), M6 (QA) | `PUT /api/auth/change-password` |
| **W4** | Enable client/server connectivity | CORS, network binding, LAN test | M2, M4 (Screens) | Cross-device API access |
| **W4** | Publish Flutter integration guide | API docs, curl/dart samples | M2 (API service) | `docs/api/flutter-guide.md` |
| **W4** | Resolve integration & schema issues | Multi-table foreign keys, flow | M3, M4, M5 | Verified joint test flow |
| **W5** | Implement expiry-alert SQL | `generate_expiry_alerts()` | M3 (Batch schema) | `src/sql/generate_expiry_alerts.sql` |
| **W5** | Schedule expiry checks | Daily 06:00 cron, startup check | M1 (Self) | `src/jobs/expiryJob.js` |
| **W5** | Review sale locking & rollback | `FOR UPDATE` locks, FEFO, atomicity | M4 (Sales), M6 (QA) | POS transaction sign-off |
| **W6** | Generate low-stock alerts after sales | Post-sale threshold triggers | M4 (Sales), M3 (Alerts) | `src/services/alertService.js` |
| **W6** | Verify scheduled jobs & observability | Birthday job, duplicate guard | M5 (Birthday job) | Job audit & graceful shutdown |
| **W6** | Implement basic admin APIs (+) | User CRUD, settings, audit | M2 (Admin UI), M6 (QA) | `src/controllers/adminController.js`|
| **W7** | Freeze features & triage fixes | Code freeze, bug fixes | All members | RC release branch |
| **W7** | Harden API & tune database | Helmet, rate limits, indexes | M3 (Indexes), M6 (QA) | Security audit, EXPLAIN ANALYZE |
| **W7** | Automate & rehearse DB backup | `pg_dump`, test restore | M6 (Restore checklist) | `scripts/backup/backup.ps1` |
| **W8** | Install & configure local server | Node/PG install on pharmacy PC | M3 (Final schema) | Live on-premise database |
| **W8** | Configure startup & LAN access | Windows service, firewall, Wi-Fi | M2 (Release builds) | Unattended background service |
| **W8** | Complete operational handover | Runbook, credential transfer | M6 (Sign-off), M5 (Training)| `docs/deployment/handover.md` |

