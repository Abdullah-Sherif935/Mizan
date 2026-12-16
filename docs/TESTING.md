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
3. **Export Service Tests** (`test/export_service_test.dart` — 2 tests):
   - CSV export exact decimal formatting and headers
   - PDF financial report generation (`%PDF` header validation)
4. **Live Supabase Integration & Cross-User RLS Suite**:
   - Executed directly against live Mizan PostgreSQL (`wfnpqxywslryoyxpniwa`) inside rolled-back transactions testing `ensure_user_bootstrap`, `create_financial_account`, `post_income` (plus idempotency replay), `post_expense`, `post_transfer` (with fee), `post_adjustment`, `create_debt_entry`, `record_debt_payment`, `get_dashboard_summary`, `reverse_journal_entry`, `process_due_recurring_transactions` (idempotency), cross-user `User A` vs `User B` vs `anon` RLS isolation, and `trg_verify_journal_entry_balance` unbalanced-entry rejection.

## Running Tests Locally

```bash
flutter analyze
flutter test -r expanded
```
