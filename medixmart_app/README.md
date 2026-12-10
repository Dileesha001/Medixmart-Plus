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
|   |-- config/                # ApiConfig (multi-platform host resolver), AppTheme, AppAssets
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
|   |   |-- suppliers/         # Placeholder (pending)
|   |   |-- stock/             # Placeholder — Receive Batches (pending)
|   |   |-- customers/         # Placeholder (pending)
|   |   |-- credit/            # Placeholder (pending)
|   |   |-- reports/           # Placeholder (pending)
|   |   `-- categories/        # Placeholder (categories currently managed via Medicines modal)
|   |-- widgets/               # Shared design-system components (MmButton, MmInputField, StatusBadge, KPI cards, etc.)
|   `-- utils/                 # Formatting helpers (LKR currency, dates)
|-- assets/
|   |-- icons/                 # Custom SVG navigation and status icons
|   `-- images/                # Brand emblem assets
|-- test/
|   |-- unit/                  # 10 unit test suites (ApiClient, models, services, providers)
|   `-- widget/                # 7 widget test suites (Auth, Dashboard, Medicines, POS, Alerts, Admin, shared widgets)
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
- **POS Checkout & Sales History:** Live `/api/sales` checkout flow, cart management, FEFO invoice receipt modal, and filterable sales history.
- **Medicines & Categories:** Debounced search, server-side pagination, category management modal, medicine CRUD/soft-deactivation, and Admin/Pharmacist RBAC controls.
- **Alerts Center:** Expiry (`<= 7 months` / expired) and low-stock alert filtering, resolution, and Admin scan triggers.
- **Administration & Staff Security:** Password rotation, staff user CRUD, role/status management, pharmacy settings, and sanitized audit logs.

### Pending
- **Receive Batches / Suppliers** (`screens/stock/`, `screens/suppliers/`)
- **Customers & Credit Repayments** (`screens/customers/`, `screens/credit/`)
- **Reports & Exports** (`screens/reports/`)
- **End-to-end `integration_test/` suite** and release packaging (Windows installer & Android APK)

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
When no custom server address is saved, `ApiConfig` resolves:
- **Windows desktop:** `http://127.0.0.1:3000/api`
- **Android emulator:** `http://10.0.2.2:3000/api`
- **Web:** `http://localhost:3000/api`

For physical Android devices on the pharmacy Wi-Fi network, enter the host PC's LAN IP (e.g. `192.168.1.100` or `http://192.168.1.100:3000`) in the **Server Connection** settings.

---

## 5. Testing & Static Analysis

```bash
# Static analysis
flutter analyze

# Run all unit and widget tests (17 test files)
flutter test
```

Desktop and mobile UAT verification screenshots for all implemented screens are archived in [`docs/testing/uat/`](../docs/testing/uat/).

---

## 6. Related Documentation

- [Flutter API integration guide](../docs/api/flutter-integration-guide.md)
- [Flutter auth integration guide](../docs/api/flutter-auth-integration.md)
- [API conventions](../docs/api/conventions.md)
- [Folder guide](../docs/folder-structure.md)
- [Project overview](../docs/project-overview.md)
