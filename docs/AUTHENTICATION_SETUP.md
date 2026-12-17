# Authentication Setup (Google Sign-In & Supabase Auth)

Mizan uses **Supabase Authentication** with PKCE flow, persistent sessions, automatic token refresh, post-login profile & ledger bootstrapping (`ensure_user_bootstrap`), secure logout, and verified account deletion (`delete-account` Edge Function).

## Implemented Flows

1. **Web Google Sign-In**: Uses `supabase.auth.signInWithOAuth(OAuthProvider.google, redirectTo: Uri.base.origin, queryParams: {'access_type': 'offline', 'prompt': 'select_account'})`.
2. **Android / iOS Native Google Sign-In**: Uses `google_sign_in` v7 (`GoogleSignIn.instance.initialize` + `authenticate()`) to obtain an OIDC `idToken` and exchanges it with `supabase.auth.signInWithIdToken` when `GOOGLE_WEB_CLIENT_ID` is provided. Falls back automatically to Supabase PKCE browser OAuth (`com.mizan.app://login-callback`) when native client IDs are absent.
3. **Email & Password Authentication**: Built-in fallback sign-in and sign-up flow for immediate testing and users who prefer email credentials.
4. **Account Deletion Workflow**: Calls the deployed `delete-account` Supabase Edge Function (`verify_jwt: true`), which validates the caller's JWT, deletes all user files from `mizan-attachments`, and deletes the `auth.users` row (cascading all financial tables).

## Live Google OAuth Configuration Status (Verified 2026-12-17)

Google Sign-In is **ENABLED and LIVE** on the Mizan Supabase project (`wfnpqxywslryoyxpniwa`) and verified end-to-end in Chrome (`PASS`, 0 console errors):

1. **Google Cloud Console Project**: `Mizan` (`mizan-518010`)
   - **OAuth 2.0 Web Client (`Mizan Web`)**:
     - Client ID (non-secret): `669319293277-ml09c42u87ki380jmcofrq0fbl2j7ult.apps.googleusercontent.com`
     - Authorized Redirect URI: `https://wfnpqxywslryoyxpniwa.supabase.co/auth/v1/callback`
     - Authorized JavaScript Origins: `http://127.0.0.1:8080`, `http://localhost:8080`, `https://wfnpqxywslryoyxpniwa.supabase.co`
   - **OAuth Consent Screen**: External (`Testing` mode with `shryfb935@gmail.com` as test user). Before public Play Store / production launch, add Privacy Policy & Homepage URLs in Google Auth Platform Branding and click **Publish App** so any public Google account can sign in.
2. **Supabase Dashboard -> Authentication -> Providers -> Google**:
   - **ENABLED** (Client ID + Client Secret saved directly in Supabase Dashboard; never stored in source control).
3. **Supabase Dashboard -> Authentication -> URL Configuration**:
   - **Redirect URLs configured**: `http://127.0.0.1:8080`, `http://127.0.0.1:8080/**`, `http://localhost:8080`, `http://localhost:8080/**`, `com.mizan.app://login-callback`.

## Android Google Sign-In Modes

Mizan supports **two Android Google Sign-In paths**:

1. **Ready Immediately (PKCE Browser / Custom Tab Deep Link — No SHA-1 Required)**:
   - Works out-of-the-box on any Android Debug or Release APK using `com.mizan.app://login-callback` (configured in `android/app/src/main/AndroidManifest.xml` with `<intent-filter>` and Android 11+ `https` `<queries>`).
2. **Optional Native One-Tap (`google_sign_in` v7)**:
   - On a machine with Android SDK & `keytool`, create an **Android OAuth Client ID** in Google Cloud Console (`mizan-518010`) with package name `com.mizan.app` and your debug/release SHA-1 fingerprint, then build/run Flutter with:
   ```bash
   flutter run \
     --dart-define=GOOGLE_WEB_CLIENT_ID=669319293277-ml09c42u87ki380jmcofrq0fbl2j7ult.apps.googleusercontent.com
   ```
