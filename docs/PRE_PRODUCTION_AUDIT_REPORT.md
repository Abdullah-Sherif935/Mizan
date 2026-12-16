# Mizan — Final Pre-Production Audit Report

**Audit Date:** 2026-12-16  
**Git Branch:** `pre-production-audit` (backup tag: `backup-before-pre-prod-audit` on `main`)  
**Final Release Recommendation:** **READY WITH DOCUMENTED LIMITATIONS**

---

## 1. Executive Summary & Audit Scope

A full end-to-end pre-production audit of **Mizan** was performed across:
1. Double-entry financial accounting integrity (Dart `FinancialEngine` + PostgreSQL RPCs & triggers across all 15 required accounting scenarios).
2. Supabase database schema, constraints, triggers, RLS isolation, Storage policies, Edge Functions, and Security/Performance Advisors.
3. Authentication lifecycle (registration, verification, login, invalid credentials, password reset, logout local cache cleanup, Google OAuth readiness, account deletion).
4. Offline-first SQLite synchronization queue (FIFO replay, idempotency, conflict detection, logout cache hygiene).
5. Responsive UI/UX in live Chrome (`1280x800` desktop + `390x844` mobile, English LTR & Arabic RTL, Light & Dark themes).
6. Reports & exports (CSV UTF-8 BOM, Arabic + English Unicode PDF font embedding).
7. Live PostgreSQL (1k / 5k / 10k transactions) and Dart (10k entries) performance benchmarks.
8. Release build and secret-leak verification for Web, Android configuration, and iOS configuration.

---

## 2. Issues Discovered, Severity, Root Cause & Fixes

| ID | Severity | Area | Root Cause | Fix Implemented | Regression Test / Evidence |
|---|---|---|---|---|---|
| **AUD-01** | **Critical** | Accounting / DB | `reverse_journal_entry` reversed ledger lines for `debt_lent` / `debt_borrowed` without checking active payments or cancelling the `debts` record, causing a `debts` vs. ledger balance mismatch. | Migration `0007_mizan_preprod_integrity_hardening`: blocks initial debt reversal if active payments exist; otherwise cancels `debts` (`remaining_amount = 0`, `status = 'cancelled'`) atomically. | Live PostgreSQL 15-scenario + guard test suite (`PASS`) |
| **AUD-02** | **High** | Security / Edge Function | `delete-account` Edge Function v1 called `storage.list(user.id)` non-recursively, leaving nested `<user_id>/<entry_id>/<file>` receipts orphaned in Storage on account deletion. | Updated `supabase/functions/delete-account/index.ts` with recursive `collectUserStoragePaths()` traversal + batched removal; redeployed **v2** (`ACTIVE`, `verify_jwt: true`). | Live Supabase deployment verified (v2 `ACTIVE`) |
| **AUD-03** | **High** | Security / DB Integrity | Direct PostgREST `UPDATE` calls could tamper with immutable accounting fields (`accounts.currency_code`, `accounts.ledger_account_id`, `accounts.opening_balance`, `journal_entries.amount`, `debts.original_amount`). | Migration `0007`: added `BEFORE UPDATE` immutability triggers (`trg_guard_accounts_immutable`, `trg_guard_journal_entries_immutable`, `trg_guard_debts_immutable`). | Live PostgreSQL tamper tests confirmed rejection (`PASS`) |
| **AUD-04** | **High** | Accounting / Sync | Posting RPCs (`post_income`, `post_expense`, `post_transfer`, `post_adjustment`) allowed new transactions against archived accounts. | Migration `0007`: rejected `is_archived = true` in all posting RPCs; updated `SyncEngine._isConflictError` to flag `'archived account'` as `SyncOpStatus.conflict`. | Live PostgreSQL guard test + `test/offline_sync_test.dart` (`PASS`) |
| **AUD-05** | **High** | Auth Lifecycle | No Password Reset flow existed on `SignInScreen` / `AuthRepository`. | Added `AuthRepository.sendPasswordReset()`, bilingual `Forgot password?` dialog, and `AuthRepository.formatAuthError()` sanitized error messages. | Verified live in Chrome (`PASS`) |
| **AUD-06** | **High** | Reports / PDF | PDF export used built-in Helvetica (no Unicode/Arabic glyph support; logged Unicode warnings). | Bundled OFL `Amiri-Regular.ttf` & `Amiri-Bold.ttf` under `assets/fonts/`, wired RTL/LTR `pw.ThemeData.withFont(...)` in `ExportService`, and added UTF-8 BOM for Arabic CSV export in Excel. | `test/export_service_test.dart` (Arabic RTL + English PDF, 0 Unicode warnings, `PASS`) |
| **AUD-07** | **Medium** | Security / Privacy | `AuthRepository.signOut()` did not clear `LocalDatabase.kv_cache`. | Added `LocalDatabase.clearCache()` and called it on `signOut()`. | `test/offline_sync_test.dart` (`PASS`) |
| **AUD-08** | **Medium** | Android Config | `android/app/build.gradle.kts` had mismatched `applicationId` (`com.mizan.app.mizan`), default `minSdk`, debug-only release signing, and `FlutterActivity` instead of `FlutterFragmentActivity` (required by `local_auth`). | Aligned `applicationId` & `namespace` to `com.mizan.app`, set `minSdk = 23`, wired conditional `key.properties` signing + R8 minification, and updated `MainActivity` to `FlutterFragmentActivity`. | Verified in `android/app/build.gradle.kts` & `MainActivity.kt` |
| **AUD-09** | **Medium** | UI / State | `TransactionsScreen` did not auto-refresh when adding a transaction via the shell FAB. | Added `transactionsRevisionProvider` incremented by `invalidateFinancialProviders(ref)` and listened to in `TransactionsScreen`. | `flutter analyze` + browser verification (`PASS`) |
| **AUD-10** | **Medium** | UI / Responsive | On narrow viewports, the `Add Transaction` FAB overlapped the `Reverse Entry` button inside `TransactionDetailSheet`; switching Sign-Up → Sign-In shifted form field values; `Opening balance` rows rendered red. | Added `useRootNavigator: true` to modal sheets, `ValueKey`s to auth `TextFormField`s, neutral teal styling for opening/adjustment rows, and `softWrap: false` on period `SegmentedButton` labels. | Re-verified live in Chrome Desktop (`1280x800`) + Mobile (`390x844`) (`PASS`) |
| **AUD-11** | **Medium** | External Security | Supabase Security Advisor reports `auth_leaked_password_protection` disabled (`WARN`). | **Unresolved (External Dashboard Setting):** Requires enabling Leaked Password Protection in Supabase Auth Dashboard (Pro+ plan). Documented in `SECURITY_AUDIT_REPORT.md` and `PRODUCTION_RELEASE_CHECKLIST.md`. | Verified via `get_advisors(type: 'security')` |

---

## 3. Complete Test & Verification Summary

| Verification Suite | Result | Evidence |
|---|---|---|
| `flutter analyze` | **PASS** | `No issues found!` (0 errors, 0 warnings, 0 infos) |
| `flutter test -r expanded` | **PASS** | **20/20 passed** (14 accounting & 10k-entry tests, 3 Arabic/English PDF & CSV export tests, 3 SQLite offline-sync/conflict/cache tests) |
| Live PostgreSQL 15 Accounting Scenarios + Tamper Guards | **PASS** | All 15 scenarios + archived account + immutability triggers + debt initial reversal guards verified on `wfnpqxywslryoyxpniwa` (0 unbalanced entries) |
| Live PostgreSQL Cross-User RLS Audit | **PASS** | User A vs User B vs `anon` isolation verified on all tables, `v_account_balances`, RPCs, and private `mizan-attachments` bucket |
| Live PostgreSQL Scale Benchmark (10 accounts, 1k/5k/10k txns) | **PASS** | At 10k txns: balances `6.04 ms`, dashboard `20.18 ms`, spending `44.53 ms`, pagination `0.41 ms` |
| Web Release Build + Secret Scan | **PASS** | `flutter build web --release` succeeded (`main.dart.js` 5.15 MB, 0 secret hits) |
| Live Chrome E2E QA (Desktop `1280x800`, Mobile `390x844`, EN/AR RTL, Light/Dark) | **PASS** | 0 runtime console errors; exact dashboard numbers verified; all UI fixes confirmed |
| Android APK/AAB Release Compilation | **BLOCKED** | Host lacks Android SDK and JDK 17 (`flutter doctor`: `Unable to locate Android SDK`) |
| iOS IPA Compilation | **BLOCKED** | Host OS is Windows 10 Pro (requires macOS + Xcode) |
| Live Google OAuth Sign-In Flow | **BLOCKED** | External Google Cloud OAuth Client IDs & Supabase Google provider credentials are not provisioned |

---

## 4. Detailed Audit Companion Reports

- [ACCOUNTING_VALIDATION_REPORT.md](ACCOUNTING_VALIDATION_REPORT.md)
- [SECURITY_AUDIT_REPORT.md](SECURITY_AUDIT_REPORT.md)
- [PERFORMANCE_REPORT.md](PERFORMANCE_REPORT.md)
- [PRODUCTION_RELEASE_CHECKLIST.md](PRODUCTION_RELEASE_CHECKLIST.md)

---

## 5. Final Release Recommendation

**Status: READY WITH DOCUMENTED LIMITATIONS**

All **Critical** and **High** code, database, accounting, offline-sync, PDF rendering, and security defects identified during the audit have been resolved and verified with automated and live tests. The application is ready for staging/production release once the external configuration items in [PRODUCTION_RELEASE_CHECKLIST.md](PRODUCTION_RELEASE_CHECKLIST.md) are completed:
1. Enable Supabase Auth Leaked Password Protection & configure production Auth Redirect URLs / SMTP.
2. Provision Google Cloud Console OAuth Client IDs (Web, Android SHA-1, iOS Bundle ID) and enable Google in Supabase Auth Providers.
3. Compile and sign Android (`flutter build appbundle --release`) on an Android SDK/JDK 17 runner and iOS (`flutter build ipa --release`) on macOS/Xcode.
