# Medixmart Plus — Windows Release Packaging & Installation Guide

This directory contains the reproducible Windows x64 release packaging workflow for the **Medixmart Plus** Flutter desktop client (`medixmart_app`).

## 1. Prerequisites

### Build Machine (Maintainer)
- **Windows 10/11 (x64)** with **Windows Developer Mode enabled** (`Settings -> System -> For developers -> Developer Mode`, required by Flutter Windows plugin symlinks during compilation), **Flutter SDK** (`flutter doctor` green for Windows desktop), and Visual Studio C++ desktop build tools.
- *(Optional, recommended for Setup `.exe`)* **[Inno Setup 6](https://jrsoftware.org/isinfo.php)** (`ISCC.exe`). If Inno Setup 6 is not installed, `build-release.ps1` still produces a verified self-contained portable `.zip` release bundle.

### Pharmacy Target Computer (Clean PC — No Dev Tools Required)
- **Windows 10 or Windows 11 (x64)**.
- **Microsoft Visual C++ 2015–2022 Redistributable (x64)** (`vc_redist.x64.exe` from Microsoft Support; typically pre-installed on Windows 10/11, and checked automatically by the Inno Setup installer).
- **No Flutter SDK, Dart SDK, Git, or Visual Studio installation is required** on the pharmacy PC.

---

## 2. Building a Release

Run from the repository root in Windows PowerShell:

```powershell
# Standard build (defaults to http://127.0.0.1:3000/api for the pharmacy host PC)
.\deployment\windows\build-release.ps1

# Optional: bake in a specific pharmacy LAN server IP or HTTPS URL for secondary Windows terminals
.\deployment\windows\build-release.ps1 -DefaultApiHost 192.168.1.100:3000

# Optional: explicit portable-only build (skips Inno Setup installer compilation)
.\deployment\windows\build-release.ps1 -SkipInstaller

# Optional: skip flutter analyze/test when already verified
.\deployment\windows\build-release.ps1 -SkipChecks
```

> **Packaging safety:** Explicit `-DefaultApiHost` values are strictly validated before invoking Flutter (rejecting unsupported schemes, empty hosts, and invalid ports). Portable bundles are staged in an isolated per-run temporary directory cleaned up in a `finally` block so existing folders in `-OutputDir` are never deleted. When Inno Setup (`ISCC.exe`) runs, any pre-existing installer EXE is cleared first and the script fails if a fresh, non-empty installer EXE is not produced.

### Generated Artifacts (`output/releases/windows/`, git-ignored)
Version and build numbers are read automatically from `medixmart_app/pubspec.yaml`:
- `MedixmartPlus-v<version>-build<N>-windows-x64-portable.zip` — self-contained runtime bundle (`MedixmartPlus.exe`, `flutter_windows.dll`, plugin DLLs, `data/`).
- `MedixmartPlus-Setup-v<version>-build<N>-x64.exe` — Windows installer with Start Menu & Desktop shortcuts and uninstaller (produced automatically when Inno Setup 6 is installed).
- `SHA256SUMS-v<version>-build<N>.txt` — SHA-256 verification checksums for QA and handover.

To regenerate Windows/Android/Web icons after updating `medixmart_app/assets/images/brand_emblem.png`:
```powershell
python .\medixmart_app\tool\generate_icons.py
```

---

## 3. Installing on the Pharmacy Computer

### Option A: Windows Installer (Recommended)
1. Verify the SHA-256 hash against `SHA256SUMS-*.txt`:
   ```powershell
   Get-FileHash .\MedixmartPlus-Setup-v1.0.0-build1-x64.exe -Algorithm SHA256
   ```
2. Run `MedixmartPlus-Setup-v<version>-build<N>-x64.exe` and complete the wizard.
3. Launch **Medixmart Plus** from the Desktop or Start Menu shortcut.
4. Confirm the window title reads **Medixmart Plus**, the Medixmart emblem appears on the taskbar, and **Server Connection** shows the active API endpoint and installed release version (`v<version> (Build <N>)`).

### Option B: Portable Bundle
1. Extract `MedixmartPlus-v<version>-build<N>-windows-x64-portable.zip` to `C:\Program Files\Medixmart Plus\` or `C:\MedixmartPlus\`.
2. Run `MedixmartPlus.exe` directly (keep all `.dll` files and the `data\` folder beside the executable).

---

## 4. Upgrade, Reinstall & Settings Persistence

- Client preferences and JWT tokens are stored encrypted via Windows DPAPI (`flutter_secure_storage`) under:
  ```text
  %APPDATA%\MedixMart Pharmacy\Medixmart Plus\
  ```
- **In-place upgrades:** Running a newer `MedixmartPlus-Setup-*.exe` (same fixed Inno Setup `AppId`) replaces program files while **preserving** the saved LAN server address and user preferences.
- **Uninstalling:** Removing Medixmart Plus via **Apps & Features** deletes program files and shortcuts without wiping `%APPDATA%\MedixMart Pharmacy\Medixmart Plus\`. To perform a completely clean reset on a test machine, sign out first or delete `%APPDATA%\MedixMart Pharmacy\Medixmart Plus\` manually after uninstalling.
- **Migrating from pre-release dev builds:** Earlier development builds used `com.example\medixmart_app`. After upgrading to `MedixmartPlus.exe`, sign in once and re-enter any custom LAN IP if needed.

---

## 5. Clean-PC QA Verification Checklist
- [ ] Installed on a Windows 10/11 PC without Flutter or Visual Studio installed.
- [ ] Executable properties (`Right-click -> Properties -> Details`) show Product Name **Medixmart Plus**, Company **MedixMart Pharmacy**, and expected File Version.
- [ ] Login succeeds against the local pharmacy backend (`127.0.0.1:3000` on host PC, or static LAN IP from another terminal).
- [ ] **Settings -> Client Server Connection** displays the matching `Medixmart Plus · v<version> (Build <N>)` footer and persists custom server address across restarts.
- [ ] In-place upgrade to a newer build preserves the saved server host.
