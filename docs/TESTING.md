# Testing & Quality Assurance Guide

## Automated Test Suites

1. **Financial Engine Unit Tests** (`test/financial_engine_test.dart` — 12 tests):
   - Decimal precision (`0.1 + 0.2 == 0.3000`, 4-decimal rounding)
   - Currency mismatch rejection & explicit exchange-rate conversion
   - Positive, negative overdraft, and credit card opening balances
   - Income & expense balance updates (including negative balances)
   - Transfers with optional fees (principal excluded from income/expense)
   - Debt creation (lent & borrowed), partial repayment, partial collection, overpayment rejection, net worth preservation
   - Controlled reversal restoring exact prior balance
   - Multi-currency isolation in financial position summary
   - Unbalanced journal entry rejection
2. **Offline-First SQLite Sync Tests** (`test/offline_sync_test.dart` — 3 tests):
   - Real in-memory SQLite (`sqflite_common_ffi`) queue persistence while offline and FIFO replay on reconnect with preserved UUID idempotency keys
   - No duplicate replay on repeated sync
   - Business/accounting conflict detection (`PostgrestException` -> `SyncOpStatus.conflict`) without silent overwrite
   - Offline `kv_cache` persistence and restoration
3. **Export Service Tests** (`test/export_service_test.dart` — 3 tests):
   - CSV export exact decimal formatting, Arabic text, and headers
   - English LTR & Arabic RTL PDF financial report generation with embedded `Amiri-Regular.ttf` / `Amiri-Bold.ttf` (`%PDF` header validation, 0 Unicode warnings)
4. **Multi-Account Loan & Split Repayment Tests** (`test/multi_account_loan_and_projects_test.dart` — 8 tests):
   - Loan received into 1, 2 (Mother 13,500 = 8,000 Bank + 5,500 Cash), and 3 accounts
   - Lower allocation rejection, higher allocation rejection, currency mismatch rejection
   - SyncEngine duplicate submission / idempotency protection
   - Partial repayments (Bank & Cash), full split repayment, overpayment rejection, balanced journal lines
5. **Live Supabase Integration & Cross-User RLS Suite**:
   - Executed directly against live Mizan PostgreSQL (`wfnpqxywslryoyxpniwa`) inside rolled-back transactions covering all 15 core accounting scenarios, all 16 multi-account loan & project cost tracking scenarios, `edit_journal_entry`, immutability tamper guards, archived-account guards, recurring idempotency, cross-user `User A` vs `User B` vs `anon` RLS isolation, and `trg_verify_journal_entry_balance`.

## Running Tests Locally

```bash
flutter analyze
flutter test -r expanded
```
