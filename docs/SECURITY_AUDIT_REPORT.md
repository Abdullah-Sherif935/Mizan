# Mizan — Security Audit Report

**Audit Branch:** `pre-production-audit`  
**Audit Date:** 2026-12-16  
**Supabase Project:** `Mizan` (`wfnpqxywslryoyxpniwa`, `eu-central-1`)

---

## 1. Row Level Security (RLS) & Access Control Matrix

| Check | Scope | Result |
|---|---|---|
| RLS enabled on all `public` tables | 15 / 15 tables (`profiles`, `user_preferences`, `ledger_accounts`, `accounts`, `categories`, `debts`, `debt_payments`, `recurring_transactions`, `journal_entries`, `journal_lines`, `budgets`, `savings_goals`, `attachments`, `audit_logs`, `exchange_rates`) | **PASS** |
| Target role scoping (`TO authenticated`, no deprecated `auth.role()`) | All RLS policies | **PASS** |
| Optimized `(select auth.uid())` predicate wrapping | All RLS policies | **PASS** |
| `UPDATE` policies enforce both `USING` and `WITH CHECK` | All mutable tables | **PASS** |
| Composite ownership FKs `(referenced_id, user_id)` | Prevents cross-user references at SQL constraint level | **PASS** |
| Views respect RLS (`WITH (security_invoker = true)`) | `v_account_balances` | **PASS** |
| Least-privilege RPCs (`SECURITY INVOKER`, `SET search_path = ''`) | All 16 `public.*` RPCs | **PASS** |
| Cross-user isolation live test (`User A` vs `User B` vs `anon`) | `SELECT`, `UPDATE`, cross-user RPC account reference, and `anon` reads | **PASS** |
| Private attachment storage bucket (`mizan-attachments`) | `public = false`, 10 MB limit, strict MIME list, folder-prefix RLS `(storage.foldername(name))[1] = auth.uid()` | **PASS** |
| Account deletion Edge Function (`delete-account` v2) | `verify_jwt = true`, verifies caller via `userClient.auth.getUser()`, recursively purges `<user_id>/<entry_id>/<file>` objects, deletes `auth.users` | **PASS** |

---

## 2. Security Issues Found & Remediated During Audit

| ID | Severity | Finding | Fix Applied | Verification |
|---|---|---|---|---|
| SEC-01 | **High** | `delete-account` Edge Function v1 called `storage.list(user.id)` non-recursively, leaving nested `<user_id>/<entry_id>/<file>` receipt attachments orphaned in Storage after account deletion. | Implemented recursive `collectUserStoragePaths()` traversal + batched removal in `supabase/functions/delete-account/index.ts` and deployed **v2** (`ACTIVE`, `verify_jwt: true`). | Deployed & verified active on `wfnpqxywslryoyxpniwa`. |
| SEC-02 | **High** | Direct PostgREST `UPDATE` calls could alter immutable accounting fields (`accounts.currency_code`, `accounts.ledger_account_id`, `journal_entries.amount`, `debts.original_amount`). | Added `BEFORE UPDATE` immutability triggers (`0007_mizan_preprod_integrity_hardening`). | Live SQL tamper tests confirmed rejection. |
| SEC-03 | **Medium** | Logout (`AuthRepository.signOut`) wiped `FlutterSecureStorage` but did not clear `LocalDatabase.kv_cache`, leaving cached account snapshots on shared devices. | Added `LocalDatabase.clearCache()` and invoked it inside `AuthRepository.signOut()`. | Regression test added in `test/offline_sync_test.dart`. |
| SEC-04 | **Medium** | Raw `AuthException` / network error strings were displayed directly on Sign-In screen. | Added `AuthRepository.formatAuthError()` sanitizing errors into user-friendly messages without leaking internal tokens or stack traces. | Code verified & analyzed (`0` issues). |
| SEC-05 | **Medium** | Android `build.gradle.kts` had mismatched `applicationId` (`com.mizan.app.mizan` vs `com.mizan.app`) and hardcoded debug signing for release builds. | Standardized `applicationId = "com.mizan.app"`, raised `minSdk = 23` (required by `local_auth`/`flutter_secure_storage`), updated `MainActivity` to `FlutterFragmentActivity`, and wired conditional `key.properties` signing + R8 minification. | Verified in `android/app/build.gradle.kts`. |
| SEC-06 | **Medium (External)** | **Supabase Security Advisor Warning:** `auth_leaked_password_protection` is disabled (`WARN`). | Documented in Release Checklist — must be enabled in Supabase Dashboard (`Authentication -> Password Settings -> Leaked Password Protection`, Pro+ plan feature). | Documented transparently; cannot be toggled via SQL migration. |

---

## 3. Client Bundle & Repository Secret Audit

- Scanned compiled `build/web/main.dart.js` for `service_role`, `SUPABASE_SERVICE_ROLE_KEY`, and `GOCSPX-`: **0 matches**.
- Verified `.gitignore` excludes `.env`, `.env.*`, `dart_defines*.json`, `*.jks`, `*.keystore`, `android/key.properties`, `google-services.json`, and `GoogleService-Info.plist`.
- Only the public `SUPABASE_URL` and RLS-protected `SUPABASE_PUBLISHABLE_KEY` exist in client configuration.
