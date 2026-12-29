# Medixmart Plus — Android Release Signing & APK Packaging Guide

This directory contains the reproducible signed Android release APK packaging workflow for **Medixmart Plus** (`lk.medixmart.plus`).

## 1. Prerequisites (Build Machine)
- **Flutter SDK** and **Android SDK / JDK 17** (`flutter doctor` green for Android toolchain).
- Java `keytool` (included with JDK 17 / Android Studio's embedded JBR).

---

## 2. One-Time Private Keystore Setup (Keep Outside Git)

> **Security rule:** Never commit `.jks`, `.keystore`, or `key.properties` to Git. Both root `.gitignore` and `medixmart_app/android/.gitignore` ignore these files, and `build.gradle.kts` refuses to build a production release APK without them.

1. Create a private directory **outside** the repository (for example `C:\Users\<YOUR_USER>\medixmart-keys`):
   ```powershell
   New-Item -ItemType Directory -Path "$env:USERPROFILE\medixmart-keys" -Force
   ```
2. Generate the release signing keystore (valid for 25+ years):
   ```powershell
   keytool -genkey -v `
     -keystore "$env:USERPROFILE\medixmart-keys\medixmart-release.jks" `
     -storetype JKS `
     -keyalg RSA `
     -keysize 2048 `
     -validity 10000 `
     -alias medixmart-release
   ```
3. **Back up the keystore and its passwords securely** (offline encrypted drive / pharmacy handover vault). Losing this keystore prevents in-place upgrades of installed APKs on pharmacy tablets.
4. Copy the tracked template [key.properties.example](../../medixmart_app/android/key.properties.example) to `medixmart_app/android/key.properties`:
   ```powershell
   Copy-Item .\medixmart_app\android\key.properties.example .\medixmart_app\android\key.properties
   ```
5. Edit `medixmart_app/android/key.properties` with your keystore path (use forward slashes `/` or escaped backslashes `\\`) and passwords:
   ```properties
   storePassword=YOUR_KEYSTORE_PASSWORD
   keyPassword=YOUR_KEY_PASSWORD
   keyAlias=medixmart-release
   storeFile=C:/Users/YOUR_USER/medixmart-keys/medixmart-release.jks
   ```

---

## 3. Building the Signed Release APK

Run from the repository root in Windows PowerShell:

```powershell
# Production LAN HTTP build (cleartext HTTP scoped ONLY to 192.168.1.100; all other HTTP blocked)
.\deployment\android\build-release.ps1 -DefaultApiHost 192.168.1.100:3000

# Production HTTPS build (strictly HTTPS-only; zero cleartext exceptions)
.\deployment\android\build-release.ps1 -DefaultApiHost https://pharmacy.medixmart.lk

# Local non-production smoke build without a keystore (outputs *-debug-signed-smoke.apk)
.\deployment\android\build-release.ps1 -DefaultApiHost 192.168.1.100:3000 -AllowDebugSigningForSmokeTest -SkipChecks
```

> **Production host requirement:** `-DefaultApiHost` is required for production Android APKs and rejects emulator/loopback addresses (`10.0.2.2`, `127.0.0.1`, `localhost`) as well as malformed hosts/ports/schemes before invoking Flutter. If a release APK is ever launched without a baked-in host or saved address, the Login screen automatically prompts for first-run server setup instead of attempting `10.0.2.2`.

### Generated Artifacts (`output/releases/android/`, git-ignored)
- `MedixmartPlus-v<version>-build<N>-android-release.apk`
- `SHA256SUMS-v<version>-build<N>.txt`

---

## 4. Installing on Pharmacy Android Devices

1. **Remove older pre-release dev builds first:** Earlier development builds used `com.example.medixmart_app`. Uninstall that dev app before installing `lk.medixmart.plus` so staff do not see duplicate launcher icons.
2. **Verify checksum** against `SHA256SUMS-*.txt`.
3. Install via ADB (`adb install -r MedixmartPlus-v1.0.0-build1-android-release.apk`) or copy the APK to the tablet and install from Files (temporarily allowing installation from that source).
4. Connect the Android device to the **pharmacy Wi-Fi LAN**, open **Medixmart Plus**, tap **Server Connection** if needed, enter the pharmacy server LAN IP (e.g. `192.168.1.100`), tap **Test Connection** to confirm `Connected · PostgreSQL Healthy`, and sign in.

---

## 5. Networking, Backup Security & Upgrade Behavior

- **Permissions:** `INTERNET` and `ACCESS_NETWORK_STATE` are explicitly declared in `android/app/src/main/AndroidManifest.xml` so release builds communicate over Wi-Fi LAN without depending on debug manifests.
- **Scoped cleartext policy:** The tracked `android/app/src/main/res/xml/network_security_config.xml` defaults strictly to HTTPS (`cleartextTrafficPermitted="false"`). During release builds targeting a LAN HTTP `-DefaultApiHost` (e.g., `192.168.1.100:3000`), Gradle generates a release-only `network_security_config.xml` that scopes cleartext HTTP strictly to that single approved host while blocking all unrelated HTTP destinations (and both `ApiConfig` and `ApiClient`/`AuthService` enforce the same rule in Dart). HTTPS builds emit zero cleartext exceptions. Debug builds keep a separate `android/app/src/debug/res/xml/network_security_config.xml` limited to local loopback (`10.0.2.2`, `127.0.0.1`, `localhost`).
- **Data protection & reinstall safety:** `android:allowBackup="false"`, `android:fullBackupContent="false"`, and `res/xml/data_extraction_rules.xml` prevent Google Auto Backup or device transfer from copying JWT tokens or encrypted preferences off the pharmacy device (and prevent `flutter_secure_storage` Keystore decryption errors after reinstall).
- **In-place upgrades:** Installing a newer `versionCode` APK signed with the **same** release keystore preserves the saved LAN server host and app storage. Uninstalling and reinstalling cleanly resets app storage back to the build-time default host (`MEDIXMART_API_HOST`), or opens the first-run server setup prompt if none was baked in.

---

## 6. Clean-Device QA Verification Checklist
- [ ] Launcher icon displays the circular **Medixmart Pharmacy** emblem cleanly (no clipped text on circular/squircle launchers) and app label reads **Medixmart Plus**.
- [ ] Release APK connects over pharmacy Wi-Fi to `GET /api/health` and logs in cleanly.
- [ ] **Settings -> Client Server Connection** shows `Medixmart Plus · v<version> (Build <N>)`.
- [ ] Upgrading in place to a higher build number preserves saved LAN server configuration; uninstalling + reinstalling resets cleanly without crash.
