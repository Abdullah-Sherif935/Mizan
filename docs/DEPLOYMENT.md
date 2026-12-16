# Deployment Guide

## Environment Separation

Use separate `--dart-define-from-file` JSON files (never committed to Git) for `development` and `production`:

```json
{
  "APP_ENV": "production",
  "SUPABASE_URL": "https://wfnpqxywslryoyxpniwa.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "<YOUR_PUBLISHABLE_KEY>",
  "OAUTH_REDIRECT_URL": "com.mizan.app://login-callback",
  "GOOGLE_WEB_CLIENT_ID": "<YOUR_WEB_CLIENT_ID>.apps.googleusercontent.com",
  "GOOGLE_IOS_CLIENT_ID": "<YOUR_IOS_CLIENT_ID>.apps.googleusercontent.com"
}
```

## Web Deployment

```bash
flutter build web --release --dart-define-from-file=dart_defines.prod.json
```
Deploy the generated `build/web/` directory to Vercel, Cloudflare Pages, Firebase Hosting, or any static host supporting SPA fallback routing to `index.html`.

## Android Deployment (Requires Android SDK + JDK 17)

```bash
flutter build appbundle --release --dart-define-from-file=dart_defines.prod.json
# or APK:
flutter build apk --release --dart-define-from-file=dart_defines.prod.json
```
Configure release signing in `android/key.properties` (already ignored by `.gitignore`) before Play Store upload.

## iOS Deployment (Requires macOS + Xcode)

```bash
flutter build ipa --release --dart-define-from-file=dart_defines.prod.json
```
Add your reversed Google iOS Client ID to `ios/Runner/Info.plist` under `CFBundleURLSchemes` and configure Apple signing teams in Xcode.

## Supabase Backend

All 6 migrations and the `delete-account` Edge Function are already deployed on the connected Supabase project `wfnpqxywslryoyxpniwa`. Mirror files are kept under `supabase/`.
