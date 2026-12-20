# Mizan Supabase Migrations

All 17 migrations below have been applied directly to the connected Mizan Supabase project (`wfnpqxywslryoyxpniwa`, PostgreSQL 17.12):

| Version | Name | Summary |
|---|---|---|
| `20261216091155` | `0001_mizan_core_schema` | 15 relational tables (`UUID` PKs, `NUMERIC(19,4)` money), composite ownership FKs, `set_updated_at` triggers, deferred double-entry balance trigger `trg_verify_journal_entry_balance` |
| `20261216091220` | `0002_mizan_rls_and_storage` | RLS on 15/15 tables (`TO authenticated`, `(select auth.uid())`), `v_account_balances` (`security_invoker = true`), private `mizan-attachments` bucket + ownership storage policies |
| `20261216092137` | `0003_mizan_ledger_rpcs` | `ensure_currency_ledger_accounts`, `ensure_user_bootstrap`, `get_system_ledger_account_id`, `create_financial_account`, `post_income`, `post_expense`, `post_transfer`, `post_adjustment` |
| `20261216092600` | `0004_mizan_debt_recurring_dashboard_rpcs` | `create_debt_entry`, `record_debt_payment`, `reverse_journal_entry`, `process_due_recurring_transactions`, `get_dashboard_summary` |
| `20261216092620` | `0005_mizan_analytics_rpcs` | `get_budget_progress`, `get_spending_by_category`, `get_monthly_cashflow_series` |
| `20261216092654` | `0006_mizan_fk_covering_indexes` | 21 composite foreign-key covering indexes |
| `202612161107...` | `0007_mizan_preprod_integrity_hardening` | Immutability `BEFORE UPDATE` triggers on `accounts`, `journal_entries`, `debts`; archived-account posting guards; initial debt reversal reconciliation & active-payment block |
| `202612161131...` | `0008_mizan_edit_journal_entry_rpc` | Atomic `edit_journal_entry` RPC (reverses original + posts replacement + preserves attachments) and `attachments_update_own` RLS policy |
| `202612161142...` | `0009_mizan_multi_account_loans_and_projects` | `debt_allocations`, `projects`, `journal_entries.project_id` (expense-only check), `create_multi_account_loan`, `record_split_debt_payment`, `get_projects_summary`, `get_project_cost_report`, optional `p_project_id` on `post_expense` & `edit_journal_entry` |
| `202612170827...` | `0010_mizan_user_logo_preference` | Added `logo_key` column to `user_preferences` (default `'classic_scale'`) to persist preset app logo selection |
| `202612190924...` | `0011_mizan_add_to_debt_rpc` | Atomic `add_to_debt` RPC (single or multi-account top-up on an existing debt record) + guarded immutability trigger update |
| `202612190933...` | `0012_mizan_notifications_and_fcm_tokens` | Notification preferences on `user_preferences` + RLS-protected `user_device_tokens` table for Firebase FCM push tokens |
| `202612190950...` | `0013_mizan_project_income_expense_mode` | Added `tracking_mode` (`expense_only` \| `income_and_expense`) on `projects`, enabled income tagging on dual-mode projects in `post_income` & `edit_journal_entry`, and added `total_income`, `income_count`, and `net_profit` to `get_projects_summary` & `get_project_cost_report` |
| `202612191008...` | `0014_mizan_project_icons` | Added customizable `icon` column to `projects` and exposed `icon` + `color_hex` in `get_projects_summary` & `get_project_cost_report` |
| `20261220113500` | `0015_mizan_debt_reminders` | Created RLS-protected `debt_reminders` table (`planned_amount`, `remind_at`, `note`, `is_completed`) with composite ownership FK to `debts(id, user_id)` for scheduled installment reminders |
| `20261220130000` | `0016_mizan_spending_by_project_rpc` | Added `get_spending_by_project` RPC grouping posted expenses by `project_id` with unassigned expenses grouped as `مصاريف أخرى` / `Other Expenses` |
| `20261220153000` | `0017_mizan_savings_circles` | Created RLS-protected `savings_circles`, `savings_circle_payouts`, and `savings_circle_contributions` tables with dedicated clearing ledger accounts, `journal_entries.circle_id`, atomic double-entry RPCs (`create_savings_circle`, `update_savings_circle`, `pay_circle_contribution`, `receive_circle_payout`, `get_savings_circles_summary`), Dashboard net-position integration (`circle_owed_to_me` / `circle_i_owe`), and reversal reconciliation |

To pull the full declarative DDL snapshot with Supabase CLI on any workstation:
```bash
supabase link --project-ref wfnpqxywslryoyxpniwa
supabase db pull
```
