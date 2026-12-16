# Security & Privacy Architecture

## Key Security Controls Implemented

1. **Row Level Security (RLS) on 100% of Tables (17/17)**:
   - Every user-owned table in `public` (including `debt_allocations` and `projects`) has RLS enabled (`ALTER TABLE ... ENABLE ROW LEVEL SECURITY`).
   - All policies target `TO authenticated` explicitly (never deprecated `auth.role()`) and wrap `(select auth.uid())` for cached single-evaluation performance.
   - Cross-user isolation explicitly verified for `projects`, `debt_allocations`, `get_project_cost_report`, and cross-user `account_id` attempts inside `create_multi_account_loan`.
   - All `UPDATE` policies enforce both `USING` and `WITH CHECK` to prevent ownership reassignment (BOLA/IDOR).
   - `v_account_balances` uses `WITH (security_invoker = true)` so Postgres applies caller RLS to underlying tables.
2. **Composite Ownership Foreign Keys**:
   - Child tables reference parent rows using composite `(parent_id, user_id)` foreign keys, making cross-user references impossible even at the SQL constraint level.
3. **Immutable Audit Trail & Non-Destructive Ledger**:
   - `journal_lines`, `debt_payments`, and `audit_logs` are strictly append-only (no `UPDATE`/`DELETE` RLS policies).
   - `journal_entries` has no `DELETE` policy; corrections use `reverse_journal_entry`.
4. **Least-Privilege Functions**:
   - All accounting, debt, recurring, budget, and analytics RPCs run as `SECURITY INVOKER` with `SET search_path = ''`, preserving full RLS enforcement.
   - Account deletion runs in a verified Supabase Edge Function (`delete-account`, `verify_jwt: true`) rather than exposing `service_role` keys to clients.
5. **Key Management**:
   - Client builds never contain `SUPABASE_SERVICE_ROLE_KEY` or OAuth client secrets.
   - `.gitignore` excludes `.env`, `.env.*`, `dart_defines.json`, Android keystores, `google-services.json`, and `GoogleService-Info.plist`.
6. **Private Attachment Storage**:
   - Bucket `mizan-attachments` has `public = false`, 10 MB size cap, strict MIME allowlist, and folder-prefix RLS requiring `(storage.foldername(name))[1] = (select auth.uid())::text`.
   - File access uses short-lived signed URLs (300s expiry).
7. **Privacy & Device Security**:
   - Privacy mode (`hide_balances`) masks all balances and amounts across the UI.
   - Biometric app lock support via `local_auth` (`USE_BIOMETRIC` on Android, `NSFaceIDUsageDescription` on iOS).
   - `flutter_secure_storage` for sensitive local values and clean wipe on sign-out.

## Verified Security Audits

- **Supabase Security Advisor**: `0` lints / warnings.
- **Cross-User Isolation Test**: Verified live on PostgreSQL (`User A` vs `User B` vs `anon`):
  - `User B` read 0 rows from `accounts`, `v_account_balances`, `journal_entries`, `journal_lines`, `debts`.
  - `User B` `UPDATE` on `User A` account affected 0 rows.
  - `User B` calling `post_expense` with `User A`'s `account_id` was rejected.
  - `anon` read 0 rows from `accounts` and `journal_entries`.
  - Unbalanced double-entry insert (DR 100 / CR 90) was rejected by `trg_verify_journal_entry_balance`.
