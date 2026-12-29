# Medixmart Plus — Flutter Client

Shared Flutter/Dart client for **Medixmart Plus**, targeting Windows desktop, Android mobile/tablet, and Web (development/UAT). Powered by the Express/PostgreSQL REST API in [`medixmart-backend/`](../medixmart-backend/).

---

## 1. Technology Stack

- **Framework:** Flutter (Windows, Android, Web platform targets)
- **Dart SDK:** `>=3.2.0 <4.0.0`
- **State Management:** `provider` (`^6.1.2`)
- **Networking:** `http` (`^1.2.2`) via shared `ApiClient` with Bearer JWT injection and 401 session-revocation handling
- **Secure Persistence:** `flutter_secure_storage` (`^9.2.2`) for JWT session tokens and saved LAN server host
- **UI & Assets:** `flutter_svg` (`^2.0.10+1`), `google_fonts` (`^6.2.1`), custom Medixmart design system (`AppTheme`)
- **Testing & Linting:** `flutter_test`, `flutter_lints` (`^4.0.0`)

---

## 2. Directory Structure

```text
medixmart_app/
|-- lib/
|   |-- main.dart              # MultiProvider wiring, ApiClient session lifecycle, AuthGate entry
|   |-- config/                # ApiConfig (platform + build-time host resolver), AppReleaseInfo, AppTheme, AppAssets
|   |-- models/                # Typed models (User, Medicine, Category, Sale, Alert, Admin, Dashboard, Pagination)
|   |-- providers/             # ChangeNotifier providers (Auth, Dashboard, Medicine, POS, Alert, Staff, Admin, ServerConfig)
|   |-- services/              # Authenticated REST services backed by ApiClient
|   |-- screens/
|   |   |-- auth/              # LoginScreen, AuthGate
|   |   |-- dashboard/         # Responsive persistent shell & Live AdminDashboardScreen
|   |   |-- pos/               # PosScreen, cart panel, customer assign, FEFO receipt modal, sales history
|   |   |-- medicines/         # MedicinesScreen, medicine form dialog, category modal
|   |   |-- alerts/            # AlertsScreen (filtering, resolution, manual scan)
|   |   |-- administration/    # StaffSecurityScreen, staff CRUD dialog, pharmacy settings, audit logs, server config card
|   |   |-- suppliers/         # SuppliersScreen, supplier form dialog
|   |   |-- stock/             # ReceiveStockScreen (batch receiving & refresh)
|   |   |-- customers/         # Placeholder (pending — Member 5)
|   |   |-- credit/            # Placeholder (pending — Member 5)
|   |   |-- reports/           # Placeholder (pending — Member 6)
|   |   `-- categories/        # Categories managed via Medicines modal
|   |-- widgets/               # Shared design-system components (MmButton, MmInputField, MedicineSelector, SupplierSelector, StatusBadge, KPI cards, reconnection banner, etc.)
|   `-- utils/                 # Formatting, validation, and desktop keyboard shortcut helpers
|-- assets/
|   |-- fonts/                 # NotoSansSinhala.ttf for bilingual PDF receipts
|   |-- icons/                 # Custom SVG navigation and status icons
|   `-- images/                # Brand emblem assets (source for Windows/Android/Web app icons)
|-- tool/
|   `-- generate_icons.py      # Reproducible generator for Windows .ico, Android adaptive icons, and Web icons
|-- test/
|   |-- unit/                  # 15 unit test suites (ApiClient, models, services, providers, validators, shortcuts, PDF receipts, release config)
|   `-- widget/                # 12 widget test suites (Auth, Dashboard, Medicines, Suppliers, Receive Stock, POS, Alerts, Admin, resilience, shortcuts, shared widgets)
|-- integration_test/          # End-to-end integration tests (pending)
|-- android/                   # Android platform files
|-- windows/                   # Windows desktop platform files
|-- web/                       # Web platform files
`-- pubspec.yaml
```

---

## 3. Feature Status

### Implemented & API-Wired
- **Authentication & Session Lifecycle:** Login, logout, token persistence, automatic session restoration, and automatic state reset + redirect on `401` session revocation.
- **LAN Server Configuration:** Runtime server host configuration and health probing from the Login and Administration screens, persisted across restarts.
- **Live Dashboard:** 7-day sales bar chart, today's sales and unsettled credit KPIs, active alert preview, inventory watchlist, and periodic auto-refresh lifecycle.
- **POS Checkout & Sales History:** Live `/api/sales` checkout flow, cart management, FEFO invoice receipt modal, A4/thermal PDF receipts (with Sinhala support), and filterable sales history.
- **Medicines & Categories:** Debounced search, server-side pagination, category management modal, medicine CRUD/soft-deactivation, and Admin/Pharmacist RBAC controls.
- **Suppliers & Receive Batches:** Supplier CRUD + reusable `SupplierSelector` and validated `ReceiveStockScreen` (awaiting backend PR #37 routes on `dev`).
- **Alerts Center:** Expiry (`<= 7 months` / expired) and low-stock alert filtering, resolution, and Admin scan triggers.
- **Administration & Staff Security:** Password rotation, staff user CRUD, role/status management, pharmacy settings, sanitized audit logs, and release version visibility.
- **Desktop Accessibility & Resilience:** Keyboard navigation (`F1` shortcuts overlay), global server reconnection banner, and pending-request duplicate/back guards.
- **Release Branding & Packaging:** Production icons (`tool/generate_icons.py`), Android identity (`lk.medixmart.plus`) with release signing & `INTERNET`/LAN network config, Windows `MedixmartPlus.exe` metadata, and reproducible build scripts under `deployment/`.

### Pending
- **Customers & Credit Repayments** (`screens/customers/`, `screens/credit/` — Member 5)
- **Reports & Exports** (`screens/reports/` — Member 6)
- **End-to-end `integration_test/` suite** (Member 6)

---

## 4. Local Setup & Running

### Prerequisites
- **Flutter SDK** installed and on `PATH` (`flutter doctor`)
- Running **`medixmart-backend`** API server (default port `3000`)

### Install Dependencies
```bash
cd medixmart_app
flutter pub get
```

### Run the App
```bash
# Windows desktop
flutter run -d windows

# Android emulator or connected device
flutter run -d android

# Chrome (web preview)
flutter run -d chrome
```

### Server Connection Defaults (`lib/config/api_config.dart`)
When no custom server address is saved, `ApiConfig` uses any build-time `--dart-define=MEDIXMART_API_HOST=...` value first, otherwise resolves:
- **Windows desktop:** `http://127.0.0.1:3000/api`
- **Android emulator:** `http://10.0.2.2:3000/api`
- **Web:** `http://localhost:3000/api`

For physical Android devices on the pharmacy Wi-Fi network, either bake in the static host IP at build time (`-DefaultApiHost 192.168.1.100:3000`) or enter the host PC's LAN IP in **Server Connection** settings.

---

## 5. Testing, Static Analysis & Release Packaging

```bash
# Static analysis
flutter analyze

# Run all unit and widget tests (27 test files)
flutter test
```

For production Windows and Android builds, signing setup, and clean-device checklists, see:
- [Windows release packaging & installer guide](../deployment/windows/README.md)
- [Android release signing & APK packaging guide](../deployment/android/README.md)

Desktop and mobile UAT verification screenshots for implemented screens are archived in [`docs/testing/uat/`](../docs/testing/uat/).

---

## 6. Related Documentation

- [Flutter API integration guide](../docs/api/flutter-integration-guide.md)
- [Flutter auth integration guide](../docs/api/flutter-auth-integration.md)
- [API conventions](../docs/api/conventions.md)
- [Folder guide](../docs/folder-structure.md)
- [Project overview](../docs/project-overview.md)
