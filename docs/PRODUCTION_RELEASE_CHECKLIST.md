# Mizan — Production Release Checklist

Use this checklist before promoting Mizan from QA/staging to public production users.

## 1. Supabase Production Configuration (Manual Dashboard Steps)
- [ ] **Enable Leaked Password Protection** (`Authentication -> Providers / Password Settings -> HaveIBeenPwned check`) to clear the sole Supabase Security Advisor warning (`auth_leaked_password_protection`).
- [ ] **Configure Google OAuth Provider** (`Authentication -> Providers -> Google`): enter Google Cloud Console Web Client ID & Client Secret.
- [ ] **Configure Auth Redirect URLs** (`Authentication -> URL Configuration`):
  - Site URL: `https://<your-production-domain>`
  - Redirect URLs: `https://<your-production-domain>/**` and `com.mizan.app://login-callback`
- [ ] **Verify Custom SMTP** (recommended for production email verification & password reset deliverability instead of Supabase built-in rate-limited mailer).
- [ ] **Separate QA & Production Projects**: Provision a dedicated production Supabase project or remove QA test user `mizan.qa.2026@gmail.com` before public launch.
- [ ] Verify all **7 migrations** (`0001` through `0007`) and Edge Function `delete-account` (v2, `verify_jwt: true`) are deployed on the target environment.

## 2. Google Cloud OAuth Credentials (External)
- [ ] Create OAuth 2.0 **Web Client ID** with redirect URI `https://<project-ref>.supabase.co/auth/v1/callback`.
- [ ] Create OAuth 2.0 **Android Client ID** (`com.mizan.app`) with Play App Signing & release SHA-1 fingerprints.
- [ ] Create OAuth 2.0 **iOS Client ID** (`com.mizan.app`) and add the reversed client ID to `ios/Runner/Info.plist` under `CFBundleURLSchemes`.

## 3. Android Release Build (Requires Android SDK + JDK 17)
- [ ] Create `android/key.properties` (git-ignored) with production keystore credentials (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`).
- [ ] Run `flutter build appbundle --release --dart-define-from-file=dart_defines.prod.json`.
- [ ] Test biometric lock (`FlutterFragmentActivity`), deep-link OAuth callback, and offline SQLite sync on a physical Android device.

## 4. iOS Release Build (Requires macOS + Xcode)
- [ ] Open `ios/Runner.xcworkspace` in Xcode, configure Signing Team and Bundle ID `com.mizan.app`.
- [ ] Run `flutter build ipa --release --dart-define-from-file=dart_defines.prod.json`.
- [ ] Test Face ID, Google Sign-In, receipt upload, and offline SQLite sync on TestFlight / physical iPhone.

## 5. Web Production Deployment
- [x] `flutter analyze` passes with 0 issues.
- [x] `flutter test` passes (`20/20`).
- [x] `flutter build web --release` succeeds with zero secrets bundled in `main.dart.js`.
- [ ] Deploy `build/web/` to production HTTPS hosting (Vercel / Cloudflare Pages / Firebase Hosting) with SPA rewrite to `index.html`.
- [ ] Verify HTTPS CSP headers and live Google Sign-In redirect on the production origin.
