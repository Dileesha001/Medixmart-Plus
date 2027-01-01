# Software Requirements Specification (SRS)
## Medixmart Plus — Inventory and Batch Management Subsystem

| Field | Value |
| --- | --- |
| **Project Title** | Medixmart Plus — Mobile & Desktop Pharmacy Management System |
| **Course / Module** | IS5109 — IS Project for Community (Group 13) |
| **Institution** | Department of Computing & Information Systems, Faculty of Computing, Sabaragamuwa University of Sri Lanka |
| **Community Partner** | Medixmart Pharmacy, Near the Bridge, Belihuloya (`0756982000`) |
| **Subsystem** | Inventory and Batch Management (Database Schema, Categories, Medicines, Suppliers, Batches, Alerts, Supplier Returns, Legacy Import) |
| **Owner** | Member 3 — `22FIS0493` (`A.H.H.D.T. De Silva`) |
| **Document Version** | `1.0.0` |
| **Status** | Baseline Specification (Aligned with Live Repository) |
| **Operational Timezone** | `Asia/Colombo` (UTC+05:30) |

---

## 1. Introduction

### 1.1 Purpose
This Software Requirements Specification (SRS) defines the functional, data, interface, security, and non-functional requirements for the **Inventory and Batch Management Subsystem** of **Medixmart Plus**, owned by **Member 3**. It serves as the single engineering contract for:
- Member 3 implementing remaining backend endpoints, database scripts, alerts/returns Flutter screens, tests, and legacy data import.
- Member 1 reviewing SQL safety, transactional integrity, alerts triggers, and backend pull requests.
- Member 2 integrating shared Flutter models, navigation, theme components, and medicine/supplier screens.
- Member 4 consuming batch stock, FEFO ordering, and `POST /api/batches` from POS Checkout and Receive Stock screens.
- Member 6 executing integration tests, updating Postman collections, and compiling final academic documentation.

### 1.2 Scope
The Inventory and Batch Management subsystem replaces manual notebook stock tracking at Medixmart Pharmacy by providing:
1. **Core Relational Database Schema** (in `medixmart-backend/src/sql/`) shared across all subsystems, plus realistic synthetic seed data isolated from production migrations.
2. **Category Management** (`/api/categories`) for grouping medicines (Tablets, Syrups, Antibiotics, etc.).
3. **Medicine Catalogue Management** (`/api/medicines`) with search, category filtering, calculated available stock, reorder levels, duplicate checks, and soft deactivation.
4. **Supplier Management** (`/api/suppliers`) for tracking vendors who supply medicine deliveries.
5. **Batch Tracking & Stock Intake** (`/api/batches`) storing each delivery as an independent batch with its own supplier, batch number, received date, expiry date, quantities, and prices—supporting **FEFO** (First Expired, First Out) allocation.
6. **Expiry & Low-Stock Alert Feeds** (`/api/alerts`) supporting the configured supplier return window (7 months by default), expired stock quarantine warnings, low-stock replenishment alerts, and dashboard KPI summaries.
7. **Supplier Return Candidate View & Return Workflow** (`/api/batches/expiring?months=7`) listing near-expiry/returnable stock grouped by supplier (and optional transactional return submission if confirmed in scope).
8. **Opening-Stock CSV Import** (`scripts/data-import/`) is an operator-run local tool using direct database access; it has no HTTP or Flutter import flow.

**Out of Scope for Member 3:**
- User authentication, JWT lifecycle, RBAC middleware, and automated backups (Member 1).
- Shared Flutter app shell, routing, auth flow, Figma design system, Medicine/Supplier CRUD UI (Member 2 — consumes Member 3 APIs).
- POS checkout, `POST /api/sales` FEFO deduction transaction, and PDF receipt printing (Member 4 — reads Member 3's batch schema and contract).
- Customer directory, credit balances, repayments, and birthday messaging (Member 5).
- Sales/stock CSV & Excel report exports and formal UAT report compilation (Member 6).

### 1.3 Definitions, Acronyms, and Abbreviations

| Term | Definition |
| --- | --- |
| **API** | Application Programming Interface (JSON over HTTP REST endpoints). |
| **Batch** | A distinct delivery lot of a single medicine from a supplier, with its own `batch_number`, `received_date`, `expiry_date`, quantities, and unit prices. |
| **FEFO** | **First Expired, First Out** — dispensing eligible stock starting with the earliest `expiry_date` (`ORDER BY expiry_date ASC, id ASC`). *(Note: The original Blueprint calls this "FIFO", while the repository convention formally uses "FEFO".)* |
| **Expiry Window** | The configurable period used to identify near-expiry stock for alerts and return candidates. It defaults to 7 months and supports configured values from 1 through 36 months. |
| **Available Stock** | Sum of `current_quantity` across all batches for a medicine where `is_active = TRUE`, `current_quantity > 0`, and `expiry_date >= CURRENT_DATE` (in `Asia/Colombo`). |
| **Soft Deactivation** | Setting `is_active = FALSE` instead of executing SQL `DELETE`, preserving historical `sales` and `sale_items` foreign-key integrity. |
| **Idempotent Alert Job** | A repeatable operation that does not create duplicate unresolved alerts for the same batch or medicine condition. |
| **RBAC** | Role-Based Access Control (`admin` and `pharmacist`). |
| **UAT** | User Acceptance Testing performed with pharmacy staff. |

### 1.4 References
1. *IS5109 Project Proposal — Medixmart Plus (Group 13)*, September 2026 (`temp-docs/Community Project Proposal (1).pdf`).
2. *Medixmart Plus: Project Blueprint and 8-Week Work Plan* (`temp-docs/medixmart_plus_project_blueprint.md.pdf`).
3. *Medixmart Plus Six-Member Task Lists* (`temp-docs/medixmart_plus_six_member_task_tables.pdf`, pages 9–12 for Member 3).
4. *Medixmart Plus Architecture & API Conventions* (`docs/api/conventions.md`).
5. *Project Overview* (`docs/project-overview.md`) and *Folder Structure* (`docs/folder-structure.md`).
6. *Sale Transaction Concurrency Review* (`docs/architecture/sale-transaction-concurrency-review.md`).

---

## 2. Overall Description

### 2.1 Product Perspective
Medixmart Plus uses an **on-premise, local-first client-server architecture**. Node.js/Express and PostgreSQL run on the pharmacy's host Windows PC; both the Flutter Windows desktop client and Android mobile devices connect to the Express API over the local pharmacy Wi-Fi/LAN. All business logic, pricing authority, validation, and database writes reside strictly in the Express backend.

```mermaid
flowchart LR
    subgraph Clients["Flutter Clients (Windows Desktop & Android)"]
        M2UI["Medicines / Suppliers UI\n(Member 2)"]
        M4UI["Receive Stock / POS UI\n(Member 4)"]
        M3UI["Alerts & Supplier Return UI\n(Member 3)"]
    end

    subgraph Backend["Node.js / Express Backend (Port 3000)"]
        AUTH["Auth & Role Middleware\n(Member 1)"]
        CAT["/api/categories"]
        MED["/api/medicines"]
        SUP["/api/suppliers"]
        BAT["/api/batches"]
        ALT["/api/alerts"]
        SAL["/api/sales\n(Member 4)"]
        CRON["expiryJob.js\n06:00 Asia/Colombo"]
    end

    subgraph DB["PostgreSQL 17 (Port 5432, Localhost Only)"]
        TABLES[("categories · medicines\nsuppliers · batches\nalerts · supplier_returns*\nstock_adjustments*")]
        FUNC["generate_expiry_alerts()"]
    end

    M2UI --> AUTH
    M4UI --> AUTH
    M3UI --> AUTH
    AUTH --> CAT & MED & SUP & BAT & ALT & SAL
    CAT & MED & SUP & BAT & ALT & SAL --> TABLES
    CRON --> FUNC --> TABLES
```

*\*Planned extension tables pending team confirmation if return submission / stock adjustment audit history is enabled.*

### 2.2 User Classes and Characteristics

| Role | Description | Key Inventory Permissions |
| --- | --- | --- |
| **Admin** (`admin`) | Pharmacy Owner / Manager | Full access: create/edit/deactivate categories, medicines, and suppliers; receive batches; view alerts; resolve alerts; trigger expiry check; execute supplier returns and stock adjustments. |
| **Pharmacist** (`pharmacist`) | Dispensing & Counter Staff | Read categories, medicines, suppliers, and batches; receive incoming stock batches (`POST /api/batches`); view expiry/low-stock alerts; mark alerts acknowledged/resolved; view supplier return candidates. Cannot add/edit/deactivate master catalogue records unless policy is changed. |

### 2.3 Operating Environment
- **Server Runtime:** Node.js (LTS), Express 4.21, PostgreSQL (local socket / `127.0.0.1:5432`), `node-cron` 3.0.3.
- **Client Platforms:** Flutter (Dart `>=3.2.0 <4.0.0`) targeting **Windows Desktop** (primary host) and **Android** (mobile floor staff).
- **Client Dependencies Already Configured:** `provider`, `http`, `flutter_secure_storage`, `flutter_svg`, `google_fonts`.
- **Network:** Local pharmacy LAN/Wi-Fi; Express binds to `0.0.0.0:3000`. Clients resolve the host via `lib/config/api_config.dart`.

### 2.4 Design and Implementation Constraints
1. **PostgreSQL Single Source of Truth:** Stock values must never be computed solely in Flutter; backend SQL aggregates `batches.current_quantity`.
2. **No Hard Deletes on Transactional Entities:** Medicines, suppliers, and batches referenced by `sale_items` use `ON DELETE RESTRICT` and soft deactivation (`is_active = FALSE`).
3. **Standardized JSON Envelopes:** All endpoints must follow `docs/api/conventions.md` (`successResponse`, `paginatedResponse`, and centralized error classes from `src/utils/errors.js`).
4. **Migration Runner Safety:** `medixmart-backend/src/sql/init_db.js` automatically runs every file matching `^\d+_.*\.sql$` in sorted order. Synthetic **dummy seed data must NOT use a numbered migration filename** in `src/sql/`—place it in `src/sql/seeds/` so production stays clean.
5. **No Secrets in Git:** Credentials, real pharmacy data, and `.env` stay excluded from version control.

### 2.5 Assumptions and Dependencies
- Member 1's `authenticate`, `requireRole`, `asyncHandler`, `errorHandler`, and `db` pool remain the standard backend infrastructure.
- `generate_expiry_alerts(p_months_ahead INT DEFAULT 7)` and `src/jobs/expiryJob.js` are already implemented by Member 1 and will be reused rather than duplicated.
- Actual pharmacy legacy records (notebooks/spreadsheets) will be supplied by Medixmart Pharmacy before Week 8 CSV migration, with a private raw backup preserved outside Git.
- **Open Stakeholder Decisions (confirm before coding Week 4+ extensions):**
  1. Whether actual **Supplier Return submission** (decrementing batch stock + recording return history) is in scope for Release 1, or read-only return candidate listing only.
  2. Whether **manual Stock Adjustment** (damaged/lost stock with reason code & audit record) is required in Release 1.
  3. Whether **Purchase Orders** (separate ordered vs. received tracking) are needed, or batch receipt records alone suffice.

---

## 3. Current Repository Baseline (Gap Audit)

Before writing new code, Member 3 should note what **already exists** in `Medixmart-Plus` versus what **still needs to be built or updated**:

| Component | Repository Path | Current Status | Member 3 Action Required |
| --- | --- | --- | --- |
| Users Schema | `src/sql/01_create_users_table.sql` | Done | Verify only; do not modify |
| Categories & Medicines Schema | `src/sql/02_create_inventory_tables.sql` | Done | Verify `UNIQUE (name, strength)` NULL edge case |
| Harmonized Core Schema (`suppliers`, `batches`, `sales`, `sale_items`, `customers`, `credit_payments`, `alerts`) | `src/sql/04_create_harmonized_core_schema.sql` | Done | Reuse as baseline; add optional `supplier_returns` / `stock_adjustments` as `06_*.sql` if approved |
| Expiry Alert SQL Function & Cron | `src/sql/05_create_expiry_alert_function.sql`, `src/jobs/expiryJob.js` | Done (M1) | Coordinate low-stock trigger/helper & expiry boundary verification |
| Categories API | `src/routes/category.routes.js`, `src/controllers/category.controller.js` | Implemented | List, detail, and administrative creation; category update remains optional if the UI requires it |
| Medicines API | `src/routes/medicine.routes.js`, `src/controllers/medicine.controller.js` | Implemented | CRUD, search, validation, stock availability, earliest eligible batch/date, and expired-stock hold fields are implemented |
| Alerts API & Service | `src/routes/alert.routes.js`, `src/controllers/alert.controller.js`, `src/services/alert.service.js` | Implemented | Filtering, pagination, inventory context, summaries, resolution, and on-demand expiry generation are implemented |
| Synthetic Seed Data | *(missing)* | **Missing** | Create `src/sql/seeds/seed_dummy_data.sql` (and/or JS runner) |
| Suppliers API | `src/routes/supplier.routes.js`, `src/controllers/supplier.controller.js` | Implemented | List/search, detail, create/update, role restrictions, and soft deactivation |
| Batches API & FEFO Query | `src/routes/batch.routes.js`, `src/controllers/batch.controller.js`, `src/services/sale.service.js` | Implemented | Batch intake/list/detail, expiring candidates, and FEFO allocation are implemented |
| Low-Stock Alert Engine | `src/sql/06_create_low_stock_alert_function.sql`, batch trigger, `src/services/sale.service.js` | Implemented | Database reconciliation runs on batch changes; sale allocation calls the existing low-stock check |
| Supplier Returns API/Table | *(not implemented)* | Scope decision pending | Return-candidate listing exists; actual return recording requires stakeholder approval before schema/API work |
| Flutter Alerts Screen | `lib/screens/alerts/alerts_screen.dart` | Implemented | Alert filtering, summaries, resolving, and expiry check actions are present |
| Flutter Supplier Return Screen | `lib/screens/stock/` | Not implemented | No supplier-return candidate screen exists; build only if this UI remains in accepted scope |
| Opening-Stock CSV Import Tool | `scripts/data-import/` | Implemented as a local operator tool | Maintain the template, validation, idempotency, and test coverage. This is direct database access, not an HTTP API or Flutter feature. |

---

## 4. Functional Requirements

### 4.1 Category Management (`FR-CAT`)
- **FR-CAT-01 (List Categories — Proposal FR02):** Authenticated `admin` and `pharmacist` users shall retrieve all categories sorted alphabetically (`GET /api/categories`).
- **FR-CAT-02 (Get Category Details):** Authenticated users shall retrieve a single category by `id` (`GET /api/categories/:id`), returning `404` if not found.
- **FR-CAT-03 (Create Category):** `admin` users shall create a category with a required unique `name` and optional `description` (`POST /api/categories`). Missing/blank names return `400 VALIDATION_ERROR`; duplicate names (case-insensitive trimmed check) return `409 DUPLICATE_ENTRY`.
- **FR-CAT-04 (Optional Update Category):** If required by UI, `admin` users may update a category's name/description (`PUT /api/categories/:id`) with uniqueness validation.

### 4.2 Medicine Catalogue Management (`FR-MED`)
- **FR-MED-01 (List & Search Medicines — Proposal FR02):** Authenticated users shall list medicines with pagination (`page`, `limit`), sorting (`sortBy` whitelist, `sortOrder`), category filter (`category_id`), case-insensitive active filter (`is_active=true|false|all`, default `true`), and case-insensitive partial search matching `name`, `generic_name`, or `brand` (`GET /api/medicines?search=...` or alias `?q=...`).
- **FR-MED-02 (Calculated Available Stock):** Each medicine returned by `GET /api/medicines` and `GET /api/medicines/:id` shall include server-calculated fields aggregated from `batches`:
  - `available_stock`: `COALESCE(SUM(current_quantity), 0)` where `is_active = TRUE`, `current_quantity > 0`, and `expiry_date >= CURRENT_DATE`.
  - `earliest_batch_number`: the batch number for the eligible batch with the earliest expiry date (`null` if none).
  - `earliest_expiry_date`: that eligible batch's expiry date as `YYYY-MM-DD` (`null` if none).
  - `is_expired_hold`: boolean; true when positive-quantity expired active stock exists and no eligible available stock remains.
  The current API does not return `total_stock_all_active` or `is_low_stock`.
- **FR-MED-03 (Get Medicine by ID):** Returns full medicine details plus computed stock summary (`404` if not found).
- **FR-MED-04 (Create Medicine):** `admin` users shall add a medicine with required `name`, valid existing `category_id`, non-negative `selling_price`, optional `generic_name`, `brand`, `dosage_form` (default `'Tablet'`), `strength`, non-negative `cost_price` (default `0.00`), and non-negative integer `reorder_level` (default `10`). Duplicate `(LOWER(name), COALESCE(LOWER(strength), ''))` returns `409 DUPLICATE_ENTRY`.
- **FR-MED-05 (Update Medicine):** `admin` users shall update medicine fields, validating category existence and numeric bounds while preventing duplicate conflicts.
- **FR-MED-06 (Safe Soft Deactivation):** `admin` users shall deactivate a medicine (`PATCH /api/medicines/:id/deactivate`) setting `is_active = FALSE` without deleting historical rows. Deactivated medicines shall be excluded from default active searches and POS selling search, while historical `sale_items` remain intact.

### 4.3 Supplier Management (`FR-SUP`)
- **FR-SUP-01 (List & Search Suppliers — Proposal FR13):** Authenticated users shall list suppliers with pagination, `is_active` filter (default `true`), and case-insensitive search across `name`, `contact_person`, `phone`, and `email` (`GET /api/suppliers`).
- **FR-SUP-02 (Get Supplier Details):** Returns supplier contact details and active status by ID.
- **FR-SUP-03 (Create Supplier):** `admin` users shall create a supplier with required `name` and valid `phone`; optional `contact_person`, `email`, and `address`.
- **FR-SUP-04 (Update Supplier):** `admin` users shall update supplier details and contact info (`PUT /api/suppliers/:id`), returning `404` if missing.
- **FR-SUP-05 (Soft Deactivate Supplier):** `admin` users shall deactivate a supplier (`PATCH /api/suppliers/:id/deactivate`) setting `is_active = FALSE` without breaking foreign keys in `batches`.

### 4.4 Batch Tracking & Stock Intake (`FR-BAT`)
- **FR-BAT-01 (List Batches with FEFO Ordering — Proposal FR04, FR05):** Authenticated users shall list batches (`GET /api/batches`) supporting filters: `medicine_id`, `supplier_id`, `status` (`available` | `expiring_soon` | `expired` | `depleted` | `inactive` | `all`), `include_empty` (boolean), and pagination. Default and date-filtered lists exclude zero quantities unless `include_empty=true`. Explicit `all` includes every batch. The depleted and inactive filters override quantity defaults. Results follow **FEFO**: `ORDER BY b.expiry_date ASC, b.id ASC`.
- **FR-BAT-02 (Receive New Stock Batch — Proposal FR03, FR04, FR05):** `admin` and `pharmacist` users shall record a new delivery batch (`POST /api/batches`) with:
  - `medicine_id` (must exist and have `is_active = TRUE`)
  - `supplier_id` (must exist and have `is_active = TRUE`)
  - `batch_number` (required non-empty string, unique per `medicine_id`)
  - `initial_quantity` (required integer `> 0`; initializes `current_quantity = initial_quantity`)
  - `purchase_price` (required decimal `>= 0`)
  - `selling_price` (required decimal `>= 0`)
  - `received_date` (required date `YYYY-MM-DD`, must not be after the current business date in the configured timezone)
  - `expiry_date` (required date `YYYY-MM-DD`, must be strictly after the current business date)
  - Duplicate `(medicine_id, batch_number)` returns `409 DUPLICATE_ENTRY` so separate deliveries with different expiry dates remain distinct rows.
- **FR-BAT-03 (Transactional Receipt & Response):** `POST /api/batches` validates active medicine and supplier records and inserts the batch using one database transaction. The controller locks the medicine and then the supplier until commit. The inserted batch initializes `current_quantity` from `initial_quantity`; the existing database trigger performs low-stock reconciliation. Before commit the expiry engine reconciles this batch using the configured window. The scheduled job and admin endpoint reconcile the full catalog. Any failure rolls back the receipt and alerts together. A successful request returns the created batch record directly in `data` with date fields formatted as `YYYY-MM-DD`.
- **FR-BAT-04 (Get Batch Detail):** Authenticated users shall retrieve a single batch with joined medicine and supplier details (`GET /api/batches/:id`).
- **FR-BAT-05 (Expiring / Return-Candidate Batches — Proposal FR08–FR10):** Authenticated users shall retrieve active batches with positive stock by default expiring within the next `months` via `GET /api/batches/expiring`. The default is the configured expiry window (7 months by default); an explicit `months` override must be an integer from 1 through 36. Filters include `supplier_id`, `include_expired` and `include_empty`. FEFO pagination defaults to page 1 and limit 20 (maximum 100). Check `meta.has_next` for more rows. Totals and groups apply to the current page only. `group_by=supplier` returns supplier-grouped results. Each entry includes batch, medicine, supplier, date, quantity, price, estimated return value, and expiry status fields.
- **FR-BAT-06 (Optional: Audited Stock Adjustment):** If approved in scope, `admin` users shall adjust a batch's `current_quantity` (`POST /api/batches/:id/adjust`) with a signed `quantity_delta` (or target count), mandatory `reason` (`damaged` | `lost` | `count_correction` | `opening_fix`), and `notes`. Must execute in a transaction with `FOR UPDATE` row lock, enforce `current_quantity >= 0`, write to `stock_adjustments`, and recheck low-stock/expiry alerts. Silent un-audited edits to `current_quantity` are prohibited.

### 4.5 Alerts Management (`FR-ALT`)
- **FR-ALT-01 (List Alerts with Inventory Context — Proposal FR09–FR12):** Authenticated users shall retrieve alerts (`GET /api/alerts`) filtered by `alert_type` (`expiry_warning` | `expired` | `low_stock` | `credit_overdue` | `birthday`), `severity` (`info` | `warning` | `danger`), and `is_resolved` (`true` | `false`, default `false`). Responses shall be paginated and ordered by severity (`danger` → `warning` → `info`) then `created_at DESC` (or optional `sortBy=created_at`). Where `reference_table = 'batches'` or `'medicines'`, responses shall join contextual fields (`medicine_id`, `medicine_name`, `batch_number`, `expiry_date`, `current_quantity`, `supplier_name`).
- **FR-ALT-02 (Alert Summary Counts — Proposal FR18):** Authenticated users shall retrieve aggregate unresolved counts (`GET /api/alerts/summary`): `total_active`, `danger_count`, `warning_count`, `info_count`, `expired_count`, `expiring_soon_count`, `low_stock_count` — used directly by Dashboard KPI cards and sidebar alert badges.
- **FR-ALT-03 (Resolve / Acknowledge Alert):** Authenticated users shall mark an alert resolved (`PATCH /api/alerts/:id/resolve`), setting `is_resolved = TRUE` and `resolved_at = CURRENT_TIMESTAMP`. Returns `404` if alert ID does not exist.
- **FR-ALT-04 (On-Demand Expiry Engine Run):** `admin` users shall trigger `generate_expiry_alerts(p_months_ahead)` via `POST /api/alerts/generate-expiry`, returning `data.stats` containing the expired, warning and auto-resolved counts.
- **FR-ALT-05 (Low-Stock Alert Lifecycle — Proposal FR11, FR12):** Whenever stock changes (after a committed sale, batch receipt, supplier return, or stock adjustment), the existing trigger/service path shall compute the medicine's `available_stock`:
  - If `available_stock <= reorder_level` and no unresolved `low_stock` alert exists for `reference_table = 'medicines'` and `reference_id = medicine.id`, insert one `low_stock` alert (`warning` if `> 0`, `danger` if `= 0`).
  - If a subsequent stock receipt brings `available_stock > reorder_level`, auto-resolve the active `low_stock` alert.
- **FR-ALT-06 (Idempotency):** Repeated execution of expiry or low-stock checks must never produce duplicate unresolved alerts for the same batch or medicine.

### 4.6 Supplier Return Management (`FR-RET`)
- **FR-RET-01 (View Return Candidates Grouped by Supplier):** Staff shall be able to retrieve return-candidate batches (`current_quantity > 0`) within the configured expiry window, filter by supplier, and optionally group the response by supplier. Expired batches can be included using the existing endpoint option. The Flutter return-candidate screen remains unimplemented and is required only if retained in the accepted UI scope.
- **FR-RET-02 (Optional: Submit Supplier Return — Scope Decision Required):** If approved by the pharmacy owner, `admin` users shall execute a supplier return (`POST /api/batches/:id/return`) specifying `return_quantity` (`> 0` and `<= current_quantity`), `return_date`, optional `reference_no`, and `notes`. The operation must:
  1. Run inside a single PostgreSQL transaction with `SELECT ... FROM batches WHERE id = $1 FOR UPDATE`.
  2. Insert a record into `supplier_returns` (supporting partial or full returns, with optional idempotency key to prevent double submission).
  3. Decrement `batches.current_quantity`; if depleted to `0`, auto-resolve active expiry alerts for that batch.
  4. Recheck the parent medicine's `low_stock` alert condition.
  5. Preserve all original batch and historical `sale_items` records.
- **FR-RET-03 (Scope Fallback Rule):** If actual return recording is **not** approved, the UI shall display the read-only return candidate list and export/print options without showing a misleading stock-mutating button.

### 4.7 Opening-Stock CSV Import (`FR-MIG`)
- **FR-MIG-01 (Operator CSV Template & Mapping):** The existing opening-stock importer is `scripts/data-import/import.js`, supported by `csv.js` and `stock.js`. It is a local Node.js operator tool that connects directly to the PostgreSQL database configured by the backend. It does not expose an HTTP endpoint, use HTTP authentication/audit middleware, or provide a Flutter import screen. Its UTF-8 CSV template is `scripts/data-import/example.csv`; use one row per batch with these headers (they may be reordered, but every header must appear exactly once):

  | Header | Meaning and validation |
  | --- | --- |
  | `category` | Required category name; matched by trimmed, case-insensitive name or created if missing. |
  | `medicine_name` | Required medicine name; medicine identity is `medicine_name` plus `strength`. |
  | `strength` | Required medicine strength; part of medicine identity. |
  | `dosage_form` | Required; an existing matching medicine must have the same category and dosage form. |
  | `supplier_name` | Required; must resolve uniquely by trimmed, case-insensitive name. |
  | `supplier_phone` | Required; at least seven digits, and digits must match the resolved supplier, preserving leading zeroes in the CSV. |
  | `batch_number` | Required, at most 50 characters; unique per medicine. |
  | `initial_quantity` | Positive 32-bit integer representing units currently on hand at migration. It is not the original shipment quantity before past sales. |
  | `purchase_price` | Required LKR unit price from `0` to `99,999,999.99`, with at most two decimal places. |
  | `selling_price` | Required LKR unit price from `0` to `99,999,999.99`, with at most two decimal places. |
  | `received_date` | Required `YYYY-MM-DD`; must be today or earlier in the configured business timezone. |
  | `expiry_date` | Required `YYYY-MM-DD`; must be after today in the configured business timezone. |

  Names and batch numbers are trimmed and matched case-insensitively. A UTF-8 BOM, quoted commas, escaped quotes, LF, CRLF, and mixed line endings are supported. Extra or missing headers are rejected; records with a wrong column count or embedded line breaks are reported as invalid.

- **FR-MIG-02 (Preview, Validation & Error Reporting):** Running `node import.js FILE.csv` or `node import.js FILE.csv --dry-run` previews the file without committing database changes. It validates all rows, resolves existing masters, and reports per-row results. `node import.js FILE.csv --report NEW.json` writes a report to a new path and refuses to overwrite an existing report. Output includes the target database name, planned/inserted batch and unit totals, skipped count, and row-level statuses/issues. Line numbers identify the last physical line of each CSV record. Exit code `0` means preview/import completed, `2` means row validation issues and no apply writes, and `1` means an input, database, or reporting error. If report writing fails after a successful commit, the operator must check stdout and preview before retrying.

- **FR-MIG-03 (Atomic Opening-Stock Apply & Idempotency):** `node import.js FILE.csv --apply` is the only mode that writes. The operator must verify the reported target, back up the database, and pause stock activity before applying. Apply repeats planning/validation in a transaction, takes `SHARE ROW EXCLUSIVE` locks on `categories`, `suppliers`, `medicines`, and `batches` (with a five-second lock timeout), and commits the entire file only when there are no invalid rows. Otherwise it rolls back the file. Missing categories, suppliers, and medicines may be created; existing master records are not updated. Inactive or ambiguous masters, supplier phone mismatches, and category/dosage-form mismatches are row errors.

  An exact row already represented by an active batch is reported as `already_imported`; the comparison uses `initial_quantity`, supplier, prices, and dates, not the current remaining quantity. Therefore, rerunning the opening file does not restore units already sold. Identical repeats within the same file are reported as `duplicate_in_file`. Conflicting existing batches or duplicate rows with differing values are invalid; the batch identity is `(medicine_id, batch_number)`.

  New medicines use the first planned row's purchase and selling prices as their default `cost_price` and `selling_price`; each inserted batch retains its own prices. Each inserted batch sets both `initial_quantity` and `current_quantity` to the CSV opening quantity. Consequently, imported non-expired active stock contributes to medicine availability and is eligible for the existing FEFO sale allocation; expired or inactive stock is not sellable. Batch insert triggers perform the existing low-stock reconciliation. The importer does not add an API/Flutter flow or directly run the expiry-alert job. The output provides counts and row results, but does not automatically reconcile totals against a separate source spreadsheet; operators must compare those totals with the source and resulting inventory.

### 4.8 Flutter UI Screens Owned by Member 3 (`FR-UI`)
1. **Alerts Screen (`lib/screens/alerts/alerts_screen.dart`):**
   - Filter tabs: `All`, `Expiry`, `Expired`, `Low Stock` (plus toggle for Resolved history).
   - Displays semantic icons (clock = expiring soon, warning triangle = expired, package = low stock) and badges reusing existing `AlertFeedItem` and `StatusBadge` widgets. Expiry wording should refer to the configured expiry window rather than a fixed month count.
   - Unread/unresolved emphasis; action button or swipe to resolve calling `PATCH /api/alerts/:id/resolve` and refreshing dashboard badge count.
   - Loading, empty, error, and retry states; pull-to-refresh.
2. **Supplier Return Screen (`lib/screens/stock/supplier_return_screen.dart`):**
   - Responsive `LayoutBuilder`: sortable table on Windows desktop, expandable cards on Android mobile.
   - Supplier dropdown filter, summary KPI bar (batches count, total units, estimated return value in LKR), status badges (`Expiring soon`, `Expired`); wording uses the configured expiry window.
   - Optional "Mark / Record Return" modal dialog (only if `FR-RET-02` is approved in scope).
   - Loading, empty, error, and retry states.

---

## 5. External Interface Requirements

### 5.1 REST API Endpoint Contract

All endpoints require `Authorization: Bearer <jwt_token>` and return the standard JSON envelope from `docs/api/conventions.md`.

| Method | Endpoint | Roles | Query / Body Parameters | Success |
| --- | --- | --- | --- | --- |
| `GET` | `/api/categories` | Admin, Pharmacist | — | `200` array |
| `GET` | `/api/categories/:id` | Admin, Pharmacist | — | `200` object |
| `POST` | `/api/categories` | Admin | `{ name, description? }` | `201` object |
| `GET` | `/api/medicines` | Admin, Pharmacist | `search` (or `q`), `category_id`, `is_active`, `page`, `limit`, `sortBy`, `sortOrder` | `200` paginated |
| `GET` | `/api/medicines/:id` | Admin, Pharmacist | — | `200` object + stock |
| `POST` | `/api/medicines` | Admin | `{ category_id, name, generic_name?, brand?, dosage_form?, strength?, selling_price, cost_price?, reorder_level? }` | `201` object |
| `PUT` | `/api/medicines/:id` | Admin | partial/full medicine fields | `200` object |
| `PATCH` | `/api/medicines/:id/deactivate` | Admin | — | `200` object |
| `GET` | `/api/suppliers` | Admin, Pharmacist | `search`, `is_active`, `page`, `limit` | `200` paginated |
| `GET` | `/api/suppliers/:id` | Admin, Pharmacist | — | `200` object |
| `POST` | `/api/suppliers` | Admin | `{ name, contact_person?, phone, email?, address? }` | `201` object |
| `PUT` | `/api/suppliers/:id` | Admin | partial/full supplier fields | `200` object |
| `PATCH` | `/api/suppliers/:id/deactivate` | Admin | — | `200` object |
| `GET` | `/api/batches` | Admin, Pharmacist | `medicine_id`, `supplier_id`, `status`, `include_empty`, `page`, `limit` | `200` paginated (FEFO order) |
| `GET` | `/api/batches/expiring` | Admin, Pharmacist | `months` (configured default), `supplier_id`, `include_expired`, `include_empty`, `group_by`, `page`, `limit` | `200` list or grouped |
| `GET` | `/api/batches/:id` | Admin, Pharmacist | — | `200` object |
| `POST` | `/api/batches` | Admin, Pharmacist | `{ medicine_id, supplier_id, batch_number, initial_quantity, purchase_price, selling_price, received_date, expiry_date }` | `201` batch directly in `data` |
| `POST` | `/api/batches/:id/return` *(opt.)* | Admin | `{ return_quantity, return_date?, reference_no?, notes?, idempotency_key? }` | `201` return record |
| `POST` | `/api/batches/:id/adjust` *(opt.)* | Admin | `{ quantity_delta, reason, notes }` | `201` adjustment record |
| `GET` | `/api/alerts` | Admin, Pharmacist | `alert_type`, `severity`, `is_resolved`, `page`, `limit` | `200` paginated |
| `GET` | `/api/alerts/summary` | Admin, Pharmacist | — | `200` KPI counts |
| `PATCH` | `/api/alerts/:id/resolve` | Admin, Pharmacist | — | `200` resolved alert |
| `POST` | `/api/alerts/generate-expiry` | Admin | `{ months_ahead? }` | `200` engine stats |

> **Route Ordering Rule:** In `batch.routes.js`, register `GET /expiring` **before** `GET /:id` so Express does not treat `"expiring"` as a batch ID parameter.

#### Example: `POST /api/batches` Request & Response
```json
// Request
{
  "medicine_id": 5,
  "supplier_id": 2,
  "batch_number": "B-2026-145",
  "initial_quantity": 100,
  "purchase_price": 85.00,
  "selling_price": 120.00,
  "received_date": "2026-11-05",
  "expiry_date": "2028-03-31"
}

// Response (201 Created)
{
  "success": true,
  "data": {
    "id": 42,
    "medicine_id": 5,
    "supplier_id": 2,
    "batch_number": "B-2026-145",
    "initial_quantity": 100,
    "current_quantity": 100,
    "purchase_price": "85.00",
    "selling_price": "120.00",
    "received_date": "2026-11-05",
    "expiry_date": "2028-03-31",
    "is_active": true
  },
  "meta": { "timestamp": "2026-11-05T10:15:00.000Z" }
}
```

### 5.2 Standard Error Codes Used by Inventory Module
| HTTP | Code | Trigger |
| :---: | --- | --- |
| `400` | `VALIDATION_ERROR` | Invalid inventory route IDs and malformed filters |
| `401` | `AUTH_MISSING_TOKEN` / `AUTH_INVALID_TOKEN` | Missing/expired Bearer token |
| `403` | `AUTH_FORBIDDEN_ROLE` | Pharmacist attempting an Admin-only action |
| `404` | `RESOURCE_NOT_FOUND` | Medicine, category, supplier, batch, or alert ID not found |
| `409` | `DUPLICATE_ENTRY` | Duplicate category name, medicine `(name, strength)`, or batch `(medicine_id, batch_number)` |
| `400` | `VALIDATION_ERROR` | Missing required fields, negative prices, `quantity <= 0`, non-future `expiry_date`, inactive reference |
| `422` | `STOCK_INSUFFICIENT` | Return or adjustment tries to deduct more than `current_quantity` | (proposed only)

### 5.3 Software Interfaces with Other Members
- **Member 4 (`sale.service.js`):** Queries `batches` with `FOR UPDATE` locking ordered by `expiry_date ASC, id ASC`, excluding `is_active = FALSE`, `current_quantity = 0`, and `expiry_date < CURRENT_DATE`. Decrements `batches.current_quantity` and inserts `sale_items.batch_id`.
- **Member 2 (Flutter Shell):** Reuses `ApiConfig.baseUrl`, `AuthProvider` token header, `AppTheme`/`MmColors`, `StatusBadge`, `AlertFeedItem`, `KpiSummaryCard`, and `DataTableRow`.
- **Member 1 (`expiryJob.js`):** Calls `alertService.generateExpiryAlerts(config.business.expiryWindowMonths)` daily at `06:00` (`Asia/Colombo`) and on startup.

---

## 6. Data Requirements & Database Schema

### 6.1 Entity-Relationship Diagram

```mermaid
erDiagram
    CATEGORIES ||--o{ MEDICINES : "categorizes"
    MEDICINES ||--o{ BATCHES : "stocked in"
    SUPPLIERS ||--o{ BATCHES : "supplies"
    BATCHES ||--o{ SALE_ITEMS : "allocated to"
    MEDICINES ||--o{ SALE_ITEMS : "sold as"
    SALES ||--o{ SALE_ITEMS : "contains"
    BATCHES ||--o{ SUPPLIER_RETURNS : "returned via (opt)"
    SUPPLIERS ||--o{ SUPPLIER_RETURNS : "receives return (opt)"
    BATCHES ||--o{ STOCK_ADJUSTMENTS : "adjusted via (opt)"
    USERS ||--o{ SUPPLIER_RETURNS : "authorized by"
    USERS ||--o{ STOCK_ADJUSTMENTS : "recorded by"

    CATEGORIES {
        int id PK
        varchar name UK
        text description
        timestamptz created_at
    }
    MEDICINES {
        int id PK
        int category_id FK
        varchar name
        varchar generic_name
        varchar brand
        varchar dosage_form
        varchar strength
        numeric selling_price
        numeric cost_price
        int reorder_level
        boolean is_active
    }
    SUPPLIERS {
        int id PK
        varchar name
        varchar contact_person
        varchar phone
        varchar email
        text address
        boolean is_active
    }
    BATCHES {
        int id PK
        int medicine_id FK
        int supplier_id FK
        varchar batch_number
        int initial_quantity
        int current_quantity
        numeric purchase_price
        numeric selling_price
        date received_date
        date expiry_date
        boolean is_active
    }
    ALERTS {
        int id PK
        varchar alert_type
        varchar severity
        varchar title
        text message
        varchar reference_table
        int reference_id
        boolean is_resolved
        timestamptz resolved_at
        timestamptz created_at
    }
```

### 6.2 Existing Core Integrity Constraints & Indexes
- `categories`: `UNIQUE (name)`, `idx_categories_name`.
- `medicines`: `REFERENCES categories(id) ON DELETE RESTRICT`, `CHECK (selling_price >= 0)`, `CHECK (cost_price >= 0)`, `CHECK (reorder_level >= 0)`, `CONSTRAINT uq_medicine_name_strength UNIQUE (name, strength)`, indexes on `name`, `generic_name`, `category_id`, `is_active`.
- `suppliers`: indexes on `name`, `is_active`.
- `batches`: `REFERENCES medicines(id) ON DELETE RESTRICT`, `REFERENCES suppliers(id) ON DELETE RESTRICT`, `CHECK (initial_quantity > 0)`, `CHECK (current_quantity >= 0)`, `CHECK (purchase_price >= 0)`, `CHECK (selling_price >= 0)`, `CONSTRAINT uq_medicine_batch UNIQUE (medicine_id, batch_number)`, partial FEFO index `idx_batches_fefo ON batches(medicine_id, expiry_date, current_quantity) WHERE current_quantity > 0 AND is_active = TRUE`, indexes on `expiry_date` and `supplier_id`.
- `alerts`: `CHECK (alert_type IN ('expiry_warning', 'expired', 'low_stock', 'credit_overdue', 'birthday'))`, `CHECK (severity IN ('info', 'warning', 'danger'))`, partial index `idx_alerts_active ON alerts(alert_type, is_resolved, created_at) WHERE is_resolved = FALSE`.

### 6.3 Proposed Extension Migration (`06_create_inventory_extensions.sql`, only if approved)
- **`supplier_returns`:** `id`, `batch_id FK`, `supplier_id FK`, `quantity CHECK (> 0)`, `unit_cost NUMERIC(10,2)`, `return_date DATE`, `reference_no VARCHAR(50)`, `idempotency_key VARCHAR(100) UNIQUE`, `notes TEXT`, `recorded_by INT FK users(id)`, `created_at TIMESTAMPTZ`.
- **`stock_adjustments`:** `id`, `batch_id FK`, `quantity_delta INT CHECK (quantity_delta <> 0)`, `previous_quantity INT`, `new_quantity INT CHECK (new_quantity >= 0)`, `reason VARCHAR(30)`, `notes TEXT`, `recorded_by INT FK users(id)`, `created_at TIMESTAMPTZ`.
- **Unique partial index on `medicines` for NULL strength safety:** Consider `CREATE UNIQUE INDEX IF NOT EXISTS uq_medicines_name_strength_ci ON medicines (LOWER(name), COALESCE(LOWER(strength), ''));` to prevent duplicate medicines when `strength` is `NULL`.
- **Low-stock alert helper/trigger:** `check_low_stock_alert(p_medicine_id INT)` called inside stock-changing transactions.

### 6.4 Key Business Rules & Formulas
1. **Available Stock Formula:**
   $$\text{AvailableStock}(m) = \sum_{\substack{b \in \text{batches}(m) \\ b.\text{is\_active} = \text{true} \\ b.\text{current\_quantity} > 0 \\ b.\text{expiry\_date} \ge \text{CURRENT\_DATE}}} b.\text{current\_quantity}$$
2. **Expiry Boundary Rule (`Asia/Colombo`):**
   - A batch expiring on `D` is **valid/sellable** throughout `D` until `23:59:59`.
   - Starting `00:00:00` on `D + 1` (`expiry_date < CURRENT_DATE`), it is **expired** and excluded from FEFO allocation and available stock.
3. **Configured Expiry Window (7 months by default):**
   - **Expired:** `expiry_date < CURRENT_DATE AND current_quantity > 0 AND is_active = TRUE` → `alert_type = 'expired'`, `severity = 'danger'`.
   - **Expiring Soon (Return Window):** `CURRENT_DATE <= expiry_date <= CURRENT_DATE + (expiryWindowMonths * INTERVAL '1 month') AND current_quantity > 0 AND is_active = TRUE` → `alert_type = 'expiry_warning'`, `severity = 'warning'`. The configured value is an integer from 1 through 36, defaulting to 7.
4. **Low-Stock Threshold:** Triggered when `AvailableStock(m) <= m.reorder_level`.

---

## 7. Non-Functional Requirements

| ID | Category | Requirement |
| --- | --- | --- |
| **NFR-INV-01** | Performance | Paginated medicine/batch searches and alert summaries shall respond in **< 500 ms** on the pharmacy host PC with up to 5,000 medicines and 25,000 batches, supported by PostgreSQL B-tree and partial indexes. |
| **NFR-INV-02** | Reliability & Integrity | Stock changes (receive, return, adjust) must execute inside atomic PostgreSQL transactions (`BEGIN`/`COMMIT`/`ROLLBACK`) with `FOR UPDATE` row locking where stock is deducted. Negative quantities must be impossible at the database constraint level. |
| **NFR-INV-03** | Security | Every route requires valid JWT authentication and role enforcement via `requireRole`. All SQL queries must be parameterized (`$1, $2, ...`) with whitelisted `sortBy` columns to prevent SQL injection. |
| **NFR-INV-04** | Usability & Responsiveness | Flutter Alerts and Supplier Return screens must render cleanly without overflow on both Windows desktop (`>= 1280×720`) and Android phones (`360×640+`), showing clear status text alongside color (accessible contrast). |
| **NFR-INV-05** | Maintainability | Follow `routes → controllers → services → db` separation on backend and `models → services → providers → screens` on Flutter. |
| **NFR-INV-06** | Localization & Timezone | Dates transmit as ISO `YYYY-MM-DD` / ISO-8601 UTC; business date evaluations align to `Asia/Colombo` (UTC+05:30). Currency formats as LKR (`Rs. X,XXX.XX`). |
| **NFR-INV-07** | Backup & Auditability | All batch histories, returns, and adjustments remain preserved for auditing and included in Member 1's daily `pg_dump` backups. |

---

## 8. Naming Alignment (Proposal/Blueprint vs. Live Codebase)

To avoid confusion across teammates, the **live repository schema & `docs/api/conventions.md` take precedence**:

| Concept | Older Blueprint / Proposal Name | Authoritative Live Repo Name |
| --- | --- | --- |
| Expiry-first ordering | FIFO | **FEFO** (First Expired, First Out) |
| Batch identifier | `batches.batch_no` | `batches.batch_number` |
| Batch remaining qty | `batches.quantity` | `batches.current_quantity` (+ `initial_quantity`) |
| Batch cost / sell price | `batches.cost_price` | `batches.purchase_price` + `batches.selling_price` |
| Medicine price | `medicines.unit_price` | `medicines.selling_price` (+ `cost_price`) |
| Alert type | `alerts.type` (`expiry`, `low_stock`) | `alerts.alert_type` (`expiry_warning`, `expired`, `low_stock`, `credit_overdue`, `birthday`) |
| Alert read flag | `alerts.is_read` | `alerts.is_resolved` (+ `resolved_at`) |
| Mark alert handled | `PUT /api/alerts/:id/read` | `PATCH /api/alerts/:id/resolve` |
| Medicine search query | `?q=para` | `?search=para` *(recommend accepting `?q=` as fallback alias)* |
| Response envelope | `{ success, message }` | `{ success, data, meta }` / `{ success, error: { code, message, details, timestamp } }` |

---

## 9. Verification & Acceptance Test Matrix

| Test ID | Scenario | Expected Result |
| --- | --- | --- |
| **TC-INV-01** | Create duplicate category (case-insensitive) | `409 DUPLICATE_ENTRY` returned; DB row count unchanged |
| **TC-INV-02** | Create medicine with valid category, then receive 2 batches with different expiry dates | Two distinct batch rows created; `GET /api/medicines/:id` shows summed `available_stock` |
| **TC-INV-03** | Create medicine with `strength = NULL` twice with same name | Blocked as duplicate (`409`) after adding case-insensitive unique index |
| **TC-INV-04** | Deactivate medicine with past `sale_items` | `PATCH /:id/deactivate` returns `200`, `is_active = FALSE`; hidden from default search; old sales intact |
| **TC-INV-05** | Receive batch with past `expiry_date` or `initial_quantity <= 0` | Rejected with `400 VALIDATION_ERROR`; no row inserted |
| **TC-INV-06** | Receive batch with duplicate `(medicine_id, batch_number)` | Rejected with `409 DUPLICATE_ENTRY` |
| **TC-INV-07** | `GET /api/batches?medicine_id=X` | Returned ordered strictly by `expiry_date ASC, id ASC` (FEFO) |
| **TC-INV-08** | Receive batch expiring today (`CURRENT_DATE`) vs yesterday | Yesterday excluded from `available_stock` and flagged `expired`; today valid until midnight |
| **TC-INV-09** | `GET /api/batches/expiring` and explicit `months` override | Uses the configured expiry window by default, honors valid 1–36 month overrides, and excludes `current_quantity = 0` |
| **TC-INV-10** | Run `generate_expiry_alerts()` twice | Zero duplicate unresolved alerts created on second run |
| **TC-INV-11** | Stock drops from `6` to `4` with `reorder_level = 5`; then receive `10` | `low_stock` alert created after sale; auto-resolved after receipt |
| **TC-INV-12** | Pharmacist attempts `POST /api/medicines` or `POST /api/suppliers` | Rejected with `403 AUTH_FORBIDDEN_ROLE` |
| **TC-INV-13** | Unauthenticated call to any inventory endpoint | Rejected with `401 AUTH_MISSING_TOKEN` |
| **TC-INV-14** | Supplier return exceeds `current_quantity` *(if enabled)* | `422 STOCK_INSUFFICIENT`; transaction rolled back; DB unchanged |
| **TC-INV-15** | Opening-stock CSV contains invalid expiry/quantity data or is previewed without `--apply` | Invalid rows are reported and apply does not commit any part of the file; preview leaves database tables unchanged. Automated coverage is in `scripts/data-import/import.test.js`; PostgreSQL modes are opt-in and require their documented isolated test database. |
| **TC-INV-16** | Alerts & Supplier Return Flutter screens on desktop & mobile | No overflow warnings; filters, badges, error/retry, and resolve actions work live |

---

## 10. Requirements Traceability Matrix

| Proposal FR | SRS Req ID(s) | Backend Files | Flutter Files | Test IDs |
| --- | --- | --- | --- | --- |
| **FR02** Medicine Mgmt | `FR-CAT-01..03`, `FR-MED-01..06` | `category.*`, `medicine.*` | *(M2 screens)* | `TC-INV-01..04`, `12`, `13` |
| **FR03, FR04** New Stock & Details | `FR-BAT-02..04` | `batch.routes/controller/service.js` | *(M4 Receive Stock)* | `TC-INV-02`, `05`, `06` |
| **FR05** Different Expiry Dates | `FR-BAT-01`, `FR-BAT-02` | `04_create_harmonized_core_schema.sql`, `batch.*` | `lib/screens/stock/*` | `TC-INV-02`, `07`, `08` |
| **FR07** Auto Stock Update | `FR-MED-02`, `FR-BAT-03`, `FR-ALT-05` | `medicine.controller.js`, `sale.service.js` *(M4)* | Dashboard/Medicines | `TC-INV-02`, `11` |
| **FR08–FR10** Expiry & Configured-Window Alerts | `FR-BAT-05`, `FR-ALT-01..04`, `FR-RET-01..02` | `05_create_expiry_alert_function.sql`, `alert.*`, `batch.*` | `alerts_screen.dart`, supplier return screen if retained in scope | `TC-INV-08..10`, `14`, `16` |
| **FR11, FR12** Low-Stock Alerts | `FR-ALT-05`, `FR-ALT-06` | `alert.service.js`, low-stock trigger/helper | `alerts_screen.dart` | `TC-INV-11`, `16` |
| **FR13** Supplier Mgmt | `FR-SUP-01..05` | `supplier.routes/controller.js` | *(M2 screens)* | `TC-INV-12`, `13` |
| **FR18, FR19** Dashboard & Reports | `FR-ALT-02`, `FR-BAT-05` | `alert.service.js` | Dashboard KPIs *(M2)* | `16` |
| **FR-MIG** Opening-Stock CSV Import | `FR-MIG-01..03` | `scripts/data-import/csv.js`, `import.js`, `stock.js` | No API or Flutter import feature | `TC-INV-15`, `scripts/data-import/import.test.js` |
