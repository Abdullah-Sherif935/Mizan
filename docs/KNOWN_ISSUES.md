# Known Issues & Environment Limitations

This document transparently lists environment limitations and external configuration items that cannot be completed autonomously from this workstation.

## 1. Platform Build Toolchains on Current Host

- **Android Build (`BLOCKED` locally)**: This Windows 10 host does not have Android SDK or Java/JDK installed (`flutter doctor` reports `Unable to locate Android SDK`). Android manifest permissions (`INTERNET`, `USE_BIOMETRIC`), deep-link OAuth intent filters (`com.mizan.app://login-callback`), and Gradle project scaffolding are configured, but APK/AAB compilation must be executed on a machine or CI runner with Android SDK + JDK 17 installed.
- **iOS Build (`BLOCKED` locally)**: Current OS is Windows (`Microsoft Windows 10 Pro`). Compiling iOS binaries requires macOS and Xcode. `ios/Runner/Info.plist` is pre-configured with `CFBundleURLTypes` and `NSFaceIDUsageDescription`.

## 2. External Google OAuth Credentials

- Google Cloud Console OAuth Client IDs (Web, Android SHA-1, iOS Bundle ID) and Supabase Dashboard Google Provider credentials are external account secrets and were **not** invented or hardcoded.
- Until configured in Google Cloud Console and enabled in Supabase Auth Providers, users can authenticate immediately via the built-in Email & Password sign-in/sign-up flow. See [AUTHENTICATION_SETUP.md](AUTHENTICATION_SETUP.md) for exact setup steps.

## 3. PDF Arabic Font Embedding

- The `pdf` package's built-in Helvetica font handles Latin/ASCII text cleanly (verified in `test/export_service_test.dart`). For Arabic-script PDF reports, bundling a local TTF Arabic font asset (e.g., `Cairo-Regular.ttf`) under `assets/fonts/` and loading it into `pw.ThemeData.withFont(...)` is recommended as a follow-up enhancement.

## 4. Optimistic Offline Balance Preview

- While offline transactions are immediately persisted to SQLite (`sync_queue`) and surfaced via `SyncStatusBanner`, account balance totals reflect confirmed server ledger balances until the queued operations sync automatically on reconnect.
