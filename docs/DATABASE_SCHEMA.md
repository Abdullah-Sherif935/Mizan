# Mizan Database Schema (PostgreSQL / Supabase)

All tables live in the `public` schema of the connected Supabase project (`wfnpqxywslryoyxpniwa`, PostgreSQL 17.12). Every monetary column uses **`NUMERIC(19,4)`** (never `FLOAT` or `DOUBLE PRECISION`), every primary key is a **`UUID`**, and **Row Level Security (RLS)** is enabled on 100% of tables (15/15).

## Tables Overview

| Table | Purpose | Key Constraints & Relationships |
|---|---|---|
| `profiles` | User profile & default currency | PK `id -> auth.users(id) ON DELETE CASCADE` |
| `user_preferences` | Theme, locale (`en`/`ar`), currency, privacy & biometric flags | PK `user_id -> auth.users(id) ON DELETE CASCADE` |
| `ledger_accounts` | Double-entry Chart of Accounts (`asset`, `liability`, `equity`, `income`, `expense`) | Composite unique `(id, user_id)`, normal-balance check, unique system keys per `(user_id, system_key, currency_code)` |
| `accounts` | User financial accounts (`cash`, `bank`, `wallet`, `savings`, `credit_card`, `custom`) | Composite FK `(ledger_account_id, user_id) -> ledger_accounts(id, user_id)` |
| `categories` | Bilingual default + custom income/expense categories | Composite unique `(id, user_id)`, optional FK to `ledger_accounts` |
| `debts` | Personal debts (`i_owe`, `owed_to_me`) with remaining balance & status | `remaining_amount <= original_amount`, composite FK `(account_id, user_id)` |
| `debt_payments` | Append-only partial/full debt repayments and collections | Composite FKs to `debts`, `accounts`, `journal_entries` |
| `journal_entries` | Atomic financial transaction headers (`posted` / `reversed`) | Unique `(user_id, idempotency_key)`, composite FKs to `accounts`, `categories`, `debts`, `recurring_transactions`, `reversed_entry_id` |
| `journal_lines` | Append-only double-entry debit/credit legs | `(debit > 0 AND credit = 0) OR (credit > 0 AND debit = 0)`, deferred constraint trigger `trg_verify_journal_entry_balance` enforcing `SUM(debit) = SUM(credit)` and `COUNT >= 2` |
| `budgets` | Monthly overall & category spending limits | Unique period scope index per `(user_id, year, month, category_id, currency_code)` |
| `recurring_transactions` | Automated salary, rent, bills, subscriptions, installments | Composite FKs to `accounts` and `categories`, `next_run_date` tracking |
| `savings_goals` | Savings targets with progress and optional linked account | Composite FK `(account_id, user_id)` |
| `attachments` | Private receipt metadata (`<= 10 MB`) | Composite FK `(journal_entry_id, user_id)`, references `mizan-attachments` bucket |
| `audit_logs` | Immutable append-only audit trail (`jsonb` payload) | Indexed by `(user_id, created_at desc)`, no UPDATE/DELETE RLS policies |
| `exchange_rates` | Explicit user-defined conversion rates for multi-currency support | Unique `(user_id, base_currency, quote_currency, effective_date)`, `rate > 0` |
| `debt_allocations` | Per-account receipt/repayment/collection legs for multi-account loans & split payments | Composite FKs to `debts`, `journal_entries`, `accounts`; `amount > 0`; append-only RLS |
| `projects` | Cost-tracking dimension ONLY (Active / Completed / Archived, optional budget; holds no funds) | Unique `(id, user_id)`; linked optionally to `journal_entries.project_id` with check constraint `project_id IS NULL OR entry_type IN ('expense', 'reversal')` |

## Views & Storage

- **`v_account_balances`** (`WITH (security_invoker = true)`): Dynamically calculates signed balance (`SUM(debit - credit)`) and liability `amount_owed` (`SUM(credit - debit)`) per account while strictly respecting caller RLS.
- **`mizan-attachments` Storage Bucket**: Private (`public = false`), 10 MB file size cap, restricted MIME types (`image/jpeg`, `image/png`, `image/webp`, `application/pdf`), protected by ownership policies requiring the first path segment to equal `(select auth.uid())::text`.

## Applied Migrations

1. `0001_mizan_core_schema` — 15 tables, constraints, `set_updated_at` triggers, `trg_verify_journal_entry_balance` deferred trigger, core indexes.
2. `0002_mizan_rls_and_storage` — RLS enabled on all 15 tables, optimized `(select auth.uid())` policies, `v_account_balances` (`security_invoker = true`), private `mizan-attachments` bucket and storage policies.
3. `0003_mizan_ledger_rpcs` — `ensure_currency_ledger_accounts`, `ensure_user_bootstrap`, `get_system_ledger_account_id`, `create_financial_account`, `post_income`, `post_expense`, `post_transfer`, `post_adjustment`.
4. `0004_mizan_debt_recurring_dashboard_rpcs` — `create_debt_entry`, `record_debt_payment`, `reverse_journal_entry`, `process_due_recurring_transactions`, `get_dashboard_summary`.
5. `0005_mizan_analytics_rpcs` — `get_budget_progress`, `get_spending_by_category`, `get_monthly_cashflow_series`.
6. `0006_mizan_fk_covering_indexes` — 21 composite foreign-key covering indexes resolving all Postgres FK performance lints.
7. `0007_mizan_preprod_integrity_hardening` — Immutability guards (`accounts`, `journal_entries`, `debts`), archived-account guards, and initial debt reversal reconciliation.
8. `0008_mizan_edit_journal_entry_rpc` — Atomic double-entry `edit_journal_entry` RPC + `attachments_update_own` policy.
9. `0009_mizan_multi_account_loans_and_projects` — `debt_allocations`, `projects`, `journal_entries.project_id` (expense-only check constraint), `create_multi_account_loan`, `record_split_debt_payment`, `get_projects_summary`, `get_project_cost_report`, and optional `p_project_id` on `post_expense` / `edit_journal_entry`.
