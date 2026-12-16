# Mizan — Multi-Account Loan Allocation Implementation Report

**Date:** 2026-12-16  
**Branch:** `pre-production-audit`  
**Supabase Migration:** `0009_mizan_multi_account_loans_and_projects` (`wfnpqxywslryoyxpniwa`)

---

## 1. Objective & Business Workflow

Mizan now supports receiving a single personal loan split across **1 to N** financial accounts in one atomic double-entry operation, creating **exactly one debt record** (`debts`), **exactly one balanced journal entry** (`journal_entries`), **`N + 1` balanced journal lines** (`journal_lines`), and **`N` allocation audit rows** (`debt_allocations`).

### Reference Example (Verified)
- **Lender:** Mother | **Total Loan:** `13,500.00 EGP`
- **Allocations:** `Bank = 8,000.00 EGP`, `Cash = 5,500.00 EGP`
- **Double-Entry Journal Lines (1 atomic entry):**
  - `DR Bank`: `8,000.0000`
  - `DR Cash`: `5,500.0000`
  - `CR Personal Payables`: `13,500.0000`
- **Financial Effects:**
  - `Bank` increases by `+8,000.00 EGP`, `Cash` increases by `+5,500.00 EGP`.
  - `Personal Payables` (`Money I Owe`) increases by `+13,500.00 EGP` under a single debt record (`Mother`).
  - **Period Income:** `0.00 EGP` (never classified as income).
  - **Net Worth Change:** `0.00 EGP` (`+13,500` assets − `+13,500` liability).

---

## 2. Database & Backend Implementation

### Migration `0009_mizan_multi_account_loans_and_projects`
- **`public.debt_allocations`**: Stores `debt_id`, `journal_entry_id`, `account_id`, `allocation_type` (`receipt` / `repayment` / `collection`), `amount NUMERIC(19,4) CHECK (amount > 0)`, `currency_code`, `reference_note`, composite ownership FKs, covering indexes, and append-only RLS (`TO authenticated`, `(select auth.uid()) = user_id`).
- **`public.create_multi_account_loan(...)`** (`SECURITY INVOKER`, `SET search_path = ''`):
  - Enforces idempotency via `p_idempotency_key`.
  - Validates `>= 1` allocation, every allocation `> 0`, active & user-owned account, exact currency match, and `SUM(allocations) = p_total_amount` before writing any row (zero partial commits possible).
  - Creates 1 `debts` row, 1 `journal_entries` row (`debt_borrowed`), `N` debit `journal_lines`, 1 credit `journal_lines` (`payables_personal`), `N` `debt_allocations` rows, and an `audit_logs` record.
- **`public.record_split_debt_payment(...)`** (`SECURITY INVOKER`, `SET search_path = ''`):
  - Enables repaying (or collecting) an existing debt from 1 or more accounts in a single atomic transaction while rejecting overpayment (`SUM(allocations) > remaining_amount`), updating `remaining_amount` and `status` (`partially_paid` / `settled`), and preserving complete payment history.
- **Backward Compatibility:** Existing single-account `create_debt_entry` and `record_debt_payment` RPCs remain intact and fully functional.

---

## 3. Flutter Implementation

### Files Added / Modified
- [financial_engine.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/domain/financial_engine/financial_engine.dart): Added `AccountAllocationSpec`, `buildMultiAccountLoanEntry`, and `buildSplitDebtPaymentEntry` using strict `Decimal` math.
- [debts_repository.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/debts/data/debts_repository.dart): Added `DebtAllocationInput`, `DebtAllocationRecord`, `fetchAllocations`, `createMultiAccountLoan`, and `recordSplitPayment`.
- [receive_loan_sheet.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/debts/presentation/receive_loan_sheet.dart): Interactive "Receive Loan (Multi-Account)" UI with dynamic add/remove allocation rows, live `Remaining Unallocated` / `Over-allocated` / `100% Match` status banner, exact-match submit guard, currency filtering, and optional reference notes.
- [debt_payment_sheet.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/debts/presentation/debt_payment_sheet.dart): Displays original receiving allocations breakdown on multi-account loans + adds optional **Split across multiple accounts** repayment toggle.
- [debts_screen.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/debts/presentation/debts_screen.dart): Added prominent **Receive Loan** (`استلام قرض`) action in the Debts AppBar.
- [sync_operation.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/sync/domain/sync_operation.dart) & [sync_engine.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/sync/data/sync_engine.dart): Offline-first queue support (`create_multi_account_loan`, `record_split_debt_payment`) and conflict detection.

---

## 4. Verification Results

- **Dart Unit & Sync Tests (`test/multi_account_loan_and_projects_test.dart`):** All 8 test groups covering 1/2/3-account loans, lower/higher allocation rejection, idempotency, currency mismatch, partial bank/cash repayments, split full settlement, overpayment rejection, and balanced lines — **PASS** (`28/28` total suite tests passing).
- **Live PostgreSQL Integration & Cross-User RLS Suite (`wfnpqxywslryoyxpniwa`):** All 16 scenarios executed inside an isolated rolled-back transaction — **PASS** (`0` unbalanced journal entries, cross-user `debt_allocations` & cross-user account allocation blocked).
- **`flutter analyze`:** **PASS** (`0` issues).
- **Supabase Security Advisor:** **0** new warnings on `debt_allocations` or new RPCs.
