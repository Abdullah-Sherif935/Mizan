# Mizan — Accounting Validation Report

**Audit Branch:** `pre-production-audit`  
**Audit Date:** 2026-12-16  
**Database Engine:** PostgreSQL 17.12 (`wfnpqxywslryoyxpniwa`)  
**Client Engine:** Dart `FinancialEngine` (`decimal ^3.2.7`, 4-decimal precision)

---

## 1. Accounting Invariants Audited

| Invariant | Enforcement Mechanism | Verification Status |
|---|---|---|
| Total Debits = Total Credits on every posted journal entry | Dart `BalancedJournalEntry.validate()` + PostgreSQL deferred trigger `trg_verify_journal_entry_balance` | **PASS** |
| Minimum 2 journal lines per entry; strictly positive one-sided debit or credit | PostgreSQL `CHECK` constraint `journal_lines_one_sided_positive` + deferred trigger | **PASS** |
| No floating-point monetary arithmetic | PostgreSQL `NUMERIC(19,4)` + Dart `Decimal` (`Money` value object) | **PASS** |
| Transfers never inflate Income or Expenses | `get_dashboard_summary` counts only `entry_type = 'income'` and `entry_type = 'expense'` + `transfer.fee_amount` | **PASS** |
| Debts never double-counted as Income or Expenses | `debt_lent`, `debt_borrowed`, `debt_repayment`, `debt_collection` hit `receivables_personal` / `payables_personal` only | **PASS** |
| Reversed entries excluded from totals & balanced by mirror lines | `reverse_journal_entry` marks original `status = 'reversed'` and inserts exact opposite debit/credit lines | **PASS** |
| Immutable posted history | Append-only RLS on `journal_lines` & `debt_payments` + `trg_guard_journal_entries_immutable` + `trg_guard_accounts_immutable` + `trg_guard_debts_immutable` | **PASS** |
| Currency separation | Dart `CurrencyMismatchException` + PostgreSQL currency equality checks + single-currency dashboard aggregation | **PASS** |

---

## 2. Critical & High Accounting Bugs Discovered and Fixed

### [CRITICAL] Reversing an Initial Debt Entry Left `debts` Row Open
- **Root Cause:** `reverse_journal_entry` previously reconciled `debts.remaining_amount` when reversing `debt_repayment` / `debt_collection`, but did not check active payments or cancel the `debts` row when reversing `debt_lent` / `debt_borrowed`. This could desynchronize `debts` from `receivables_personal` / `payables_personal`.
- **Fix (Migration `0007_mizan_preprod_integrity_hardening`):**
  1. Blocks reversing an initial `debt_lent` / `debt_borrowed` entry if any posted `debt_repayment` / `debt_collection` exists (`reverse debt payments first`).
  2. When no active payments exist, sets `debts.remaining_amount = 0` and `debts.status = 'cancelled'` atomically alongside the mirror ledger lines.
- **Verification:** Live PostgreSQL regression test confirmed both blocking with active payment and clean cancellation when no payment exists.

### [HIGH] Direct PostgREST Updates Could Mutate Immutable Accounting Columns
- **Root Cause:** `UPDATE` RLS policies on `accounts`, `journal_entries`, and `debts` restricted ownership (`auth.uid() = user_id`), but did not prevent a malicious or buggy client from mutating `accounts.currency_code`, `accounts.opening_balance`, `accounts.ledger_account_id`, `journal_entries.amount`, or `debts.original_amount`.
- **Fix (Migration `0007_mizan_preprod_integrity_hardening`):** Added `BEFORE UPDATE` triggers `trg_guard_accounts_immutable`, `trg_guard_journal_entries_immutable`, and `trg_guard_debts_immutable`, plus forbade transitioning `journal_entries.status` from `'reversed'` back to `'posted'`.
- **Verification:** Live PostgreSQL tamper tests confirmed `UPDATE accounts SET currency_code = 'USD'` and `UPDATE journal_entries SET amount = 1.00` are rejected.

### [HIGH] Archived Accounts Accepted New Postings
- **Root Cause:** `post_income`, `post_expense`, `post_transfer`, and `post_adjustment` checked account ownership but did not reject `is_archived = true`.
- **Fix (Migration `0007_mizan_preprod_integrity_hardening`):** Added explicit `is_archived` rejection across all posting RPCs while preserving `reverse_journal_entry` on historical entries. Also added `'archived account'` to `SyncEngine._isConflictError` so offline postings against an archived account surface as an explicit conflict.

---

## 3. All 15 Required Accounting Scenarios — Live Verification Results

Executed against live PostgreSQL (`wfnpqxywslryoyxpniwa`) inside an isolated rolled-back QA transaction (`audit15@mizan.test`) and mirrored in `test/financial_engine_test.dart`:

| # | Scenario | Action Executed | Verified Result | Status |
|---|---|---|---|---|
| 1 | Account opening balances | Bank `+10,000.00`, Wallet `0.00`, Credit Card `-1,250.00`, USD Savings `+500.00 USD` | All 4 opening entries balanced; liability vs asset separated | **PASS** |
| 2 | Record income | `+5,432.15 EGP` to Bank | DR Bank / CR Income; Bank increased accurately | **PASS** |
| 3 | Record expense | `-1,200.55 EGP` from Bank | DR Expense / CR Bank | **PASS** |
| 4 | Transfer without fee | `1,500.00 EGP` Bank → Wallet (fee `0`) | DR Wallet `1,500` / CR Bank `1,500`; Income & Expense unchanged | **PASS** |
| 5 | Transfer with fee | `1,000.00 EGP` Bank → Wallet (fee `12.50`) | 4 lines (DR Wallet `1,000`, DR Fee `12.50`, CR Bank `1,012.50`) | **PASS** |
| 6 | Receivable debt | Lent `2,000.00 EGP` from Bank to Client A | DR Receivables / CR Bank; Net Worth unchanged | **PASS** |
| 7 | Partial debt collection | Collected `750.25 EGP` into Wallet | Remaining `1,249.7500`, status `partially_paid` | **PASS** |
| 8 | Remaining debt collection | Collected `1,249.75 EGP` into Bank | Remaining `0.0000`, status `settled` | **PASS** |
| 9 | Payable debt | Borrowed `900.00 EGP` into Wallet from Vendor B | DR Wallet / CR Payables; Net Worth unchanged | **PASS** |
| 10 | Partial debt payment | Repaid `350.50 EGP` from Bank | Remaining `549.5000`, status `partially_paid` | **PASS** |
| 11 | Reverse expense | Reversed `1,200.55` expense | Mirror lines posted; Bank restored; excluded from Period Expenses | **PASS** |
| 12 | Reverse transfer (with fee) | Reversed `1,000.00` + `12.50` fee transfer | All 4 mirror lines posted; fee excluded from Period Expenses | **PASS** |
| 13 | Negative balance / overdraft | Spent `3,500.25` from Wallet (`3,150.25` balance) | Wallet became `-350.0000`; counted under Total Liabilities (`2,149.5000`) | **PASS** |
| 14 | Fractional decimal precision | `0.10 + 0.20`, `5,432.15`, `3,500.25`, `1,249.75`, `549.50` | Exact `0.3000` (`Bank = 12,831.7000`, zero float drift) | **PASS** |
| 15 | Multi-currency isolation | USD account `+500.00` + `+100.00 USD`; EGP→USD direct transfer attempted | Direct transfer rejected; EGP Net Worth `10,682.2000`, USD Net Worth `600.0000` | **PASS** |

**Global Debit/Credit Audit Query:** `0` unbalanced journal entries across all generated lines.
