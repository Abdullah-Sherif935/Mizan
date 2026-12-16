# Mizan — Project Cost Tracking Implementation Report

**Date:** 2026-12-16  
**Branch:** `pre-production-audit`  
**Supabase Migration:** `0009_mizan_multi_account_loans_and_projects` (`wfnpqxywslryoyxpniwa`)

---

## 1. Accounting Separation Principles

Projects in Mizan are strictly implemented as a **cost-tracking dimension**, completely separate from financial accounts and personal loans:

- **Not a Wallet / Financial Account:** A project holds no money, has no `ledger_account_id`, produces no account balance, and cannot be used in transfers.
- **Expense-Only Association:** PostgreSQL enforces `CHECK (project_id IS NULL OR entry_type IN ('expense', 'reversal'))` on `journal_entries`, making it impossible at the database engine level to misclassify loan proceeds, income, transfers, or loan repayments as project expenses.
- **Actual Account Determines Balance:** When recording an expense (e.g., `Ceramic`, `5,000 EGP`, paid from `Bank`, Category `Ceramic`, Project `Apartment Finishing`), `Bank` decreases by `5,000 EGP` and `Apartment Finishing` accumulates `5,000 EGP` in project cost reports.
- **Zero False Loan-to-Expense Coupling:** Project expenses never reduce any loan balance, and loan repayments never increase any project's expenses.

---

## 2. Database & Reporting RPCs

- **`public.projects`**: `id`, `user_id`, `name`, `description`, `currency_code`, `budget_amount` (optional), `status` (`active` / `completed` / `archived`), `color_hex`, `start_date`, `target_end_date`, unique `(id, user_id)`, full RLS (`SELECT`, `INSERT`, `UPDATE` with `USING`+`WITH CHECK`, `DELETE`).
- **`public.journal_entries.project_id`**: Optional composite FK `(project_id, user_id) -> projects(id, user_id) ON DELETE SET NULL`, partial covering index `idx_je_project_owner`, check constraint `journal_entries_project_expense_only`, and immutability guard coverage.
- **Extended `post_expense` & `edit_journal_entry`**: Accept optional `p_project_id uuid default null`, verifying project ownership, currency match, and non-archived status. Superseded 8-param / 11-param function overloads were cleanly removed so PostgREST calls are 100% unambiguous.
- **`public.get_projects_summary()`**: Returns each project's live `total_spent` (posted expenses only), `expense_count`, and `remaining_budget`.
- **`public.get_project_cost_report(p_project_id)`**: Returns full JSONB cost analytics:
  - Total project expenses, count, optional budget & remaining budget
  - Breakdown by **Category**
  - Breakdown by **Financial Account** (shows exact spend per Bank/Cash/Wallet)
  - Breakdown by **Date**

---

## 3. Flutter UI Implementation

### Files Added / Modified
- [projects_repository.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/projects/data/projects_repository.dart): `ProjectStatus`, `ProjectSummary`, `ProjectCostReport`, `ProjectsRepository`, and Riverpod providers.
- [projects_screen.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/projects/presentation/projects_screen.dart): Create/edit projects, optional budget progress bar, status management (`Active` / `Completed` / `Archived`).
- [project_detail_screen.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/projects/presentation/project_detail_screen.dart): Full Project Cost Report (Total Expenses, Budget vs Remaining, Breakdown by Category, Breakdown by Financial Account, Breakdown by Date, Transaction History, Status switcher, and quick `+ Expense` button pre-tagged to the project).
- [add_transaction_sheet.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/transactions/presentation/add_transaction_sheet.dart): Optional `Project (Cost Tracking)` dropdown shown **exclusively on the Expense tab** (and preserved during Expense editing).
- [transaction_detail_sheet.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/transactions/presentation/transaction_detail_sheet.dart): Displays linked Project badge on tagged expenses.
- [app_router.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/core/router/app_router.dart), [reports_screen.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/reports/presentation/reports_screen.dart), [settings_screen.dart](file:///e:/Eng%20Abdullah/Antigravity/Mizan/lib/features/settings/presentation/settings_screen.dart): Wired `/projects` and `/projects/:id` routes and shortcuts.

---

## 4. Verification Results

- **Live PostgreSQL Integration Suite (Scenarios 12–15):**
  - Created `Apartment Finishing` (`budget: 20,000 EGP`), recorded `Ceramic` (`5,000` from `Bank`) + `Paint` (`2,500` from `Cash`).
  - Verified `total_expenses = 7,500.0000`, `remaining_budget = 12,500.0000`, `by_account` has 2 distinct accounts (`Bank 5,000` & `Cash 2,500`).
  - Verified project expenses did **not** reduce the `Mother` loan balance (`13,500.0000` unchanged).
  - Verified repaying the `Mother` loan did **not** increase `Apartment Finishing` project expenses (`7,500.0000` unchanged).
  - Verified cross-user RLS: `User B` saw `0` rows in `projects` and was rejected when calling `get_project_cost_report(User A's project)`.
- **`flutter analyze`:** **PASS** (`0` issues) | **`flutter test`:** **PASS** (`28/28`) | **`flutter build web --release`:** **PASS**.
