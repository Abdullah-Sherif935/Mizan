# Authentication Setup (Google Sign-In & Supabase Auth)

Mizan uses **Supabase Authentication** with PKCE flow, persistent sessions, automatic token refresh, post-login profile & ledger bootstrapping (`ensure_user_bootstrap`), secure logout, and verified account deletion (`delete-account` Edge Function).

## Implemented Flows

1. **Web Google Sign-In**: Uses `supabase.auth.signInWithOAuth(OAuthProvider.google, redirectTo: Uri.base.origin)`.
2. **Android / iOS Native Google Sign-In**: Uses `google_sign_in` v7 (`GoogleSignIn.instance.initialize` + `authenticate()`) to obtain an OIDC `idToken` and exchanges it with `supabase.auth.signInWithIdToken` when `GOOGLE_WEB_CLIENT_ID` is provided. Falls back to Supabase PKCE browser OAuth (`com.mizan.app://login-callback`) when native client IDs are absent.
3. **Email & Password Authentication**: Built-in fallback sign-in and sign-up flow for immediate testing and users who prefer email credentials.
4. **Account Deletion Workflow**: Calls the deployed `delete-account` Supabase Edge Function (`verify_jwt: true`), which validates the caller's JWT, deletes all user files from `mizan-attachments`, and deletes the `auth.users` row (cascading all financial tables).

## Required External Google OAuth Configuration

Because Google Cloud Console OAuth credentials are external to this workspace and must never be fabricated or committed to source control, complete these steps in Google Cloud Console & Supabase Dashboard to activate live Google Sign-In:

1. **Google Cloud Console**:
   - Create an OAuth 2.0 **Web Client ID** (Authorized Redirect URI: `https://wfnpqxywslryoyxpniwa.supabase.co/auth/v1/callback`).
   - Create an **Android OAuth Client ID** with package name `com.mizan.app` and your debug/release SHA-1 fingerprints.
   - Create an **iOS OAuth Client ID** with bundle ID `com.mizan.app` and add its reversed client ID to `ios/Runner/Info.plist` under `CFBundleURLSchemes`.
2. **Supabase Dashboard -> Authentication -> Providers -> Google**:
   - Enable the Google provider and paste the Google **Web Client ID** and **Client Secret**.
3. **Supabase Dashboard -> Authentication -> URL Configuration**:
   - Add `com.mizan.app://login-callback` and your Web origin URL(s) to **Redirect URLs**.
4. **Run Flutter with `--dart-define`**:
   ```bash
   flutter run \
     --dart-define=GOOGLE_WEB_CLIENT_ID=<YOUR_WEB_CLIENT_ID>.apps.googleusercontent.com \
     --dart-define=GOOGLE_IOS_CLIENT_ID=<YOUR_IOS_CLIENT_ID>.apps.googleusercontent.com
   ```
