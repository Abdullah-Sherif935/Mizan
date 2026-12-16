# Mizan Double-Entry Financial Engine

All financial arithmetic in Mizan is centralized in:
- **Dart Domain Layer**: `lib/domain/financial_engine/money.dart`, `ledger_models.dart`, `financial_engine.dart` (powered by `Decimal`, 4-decimal scale, zero `double` math).
- **PostgreSQL RPC Layer**: Atomic `SECURITY INVOKER` functions backed by `NUMERIC(19,4)` and deferred constraint trigger `trg_verify_journal_entry_balance`.

## Core Accounting Invariants

1. **Double-Entry Balance**: Every posted journal entry has at least 2 lines and satisfies:
   $$\sum \text{Debits} = \sum \text{Credits}$$
2. **Signed Economic Account Balance**:
   $$\text{Balance}(a) = \sum_{l \in \text{lines}(a)} (\text{debit}_l - \text{credit}_l)$$
   - Positive balance = available asset value (e.g., `+10,000.00 EGP` cash/bank).
   - Negative balance = bank overdraft or credit card liability owed (e.g., `-2,500.00 EGP`).
3. **Immutability & Auditable Reversals**: Posted `journal_lines` are append-only (no UPDATE/DELETE RLS policies). Editing or removing a posted transaction calls `reverse_journal_entry`, which marks the original `status = 'reversed'` and inserts a balanced mirror entry swapping every debit and credit leg.
4. **Strict Currency Isolation**: Default currency is `EGP`. Operations between mismatched currencies throw `CurrencyMismatchException` (Dart) / Postgres exception unless an explicit exchange rate is supplied. Dashboard KPIs strictly filter to a single currency.

## Journal Entry Rules by Operation

| Operation | Debit Leg(s) | Credit Leg(s) | Cash Flow Impact | Net Worth Impact |
|---|---|---|---|---|
| **Opening Balance (+X)** | Account (`X`) | Opening Balance Equity (`X`) | None | `+X` |
| **Opening Balance (-X)** | Opening Balance Equity (`X`) | Account (`X`) | None | `-X` |
| **Income (+X)** | Destination Account (`X`) | General Income (`X`) | Income `+X` | `+X` |
| **Expense (-X)** | General Expense (`X`) | Source Account (`X`) | Expense `+X` | `-X` |
| **Transfer (X, Fee F)** | Dest Account (`X`), Transfer Fee Expense (`F`) | Source Account (`X + F`) | Expense `+F` only (principal excluded) | `-F` |
| **Adjustment (+X)** | Account (`X`) | Adjustment Equity (`X`) | None | `+X` |
| **Adjustment (-X)** | Adjustment Equity (`X`) | Account (`X`) | None | `-X` |
| **Debt Lent (Owed to Me)** | Personal Receivables (`X`) | Source Account or Equity (`X`) | None (never an expense) | `0` (if from account) |
| **Debt Borrowed (I Owe — Single)** | Dest Account or Equity (`X`) | Personal Payables (`X`) | None (never income) | `0` (if into account) |
| **Multi-Account Loan Received (`N` accounts)** | Account_1 (`A_1`), ..., Account_N (`A_N`) where $\sum A_i = X$ | Personal Payables (`X`) | None (never income) | `0` |
| **Debt Repayment (Single or Split)** | Personal Payables (`P`) | Source Account(s) ($\sum P_i = P$) | None (never an expense) | `0` |
| **Debt Collection (Single or Split)** | Dest Account(s) ($\sum P_i = P$) | Personal Receivables (`P`) | None (never income) | `0` |
| **Project Expense** | General Expense (`X`) | Source Account (`X`) | Expense `+X` (tagged `project_id`) | `-X` |
| **Reversal** | Exact mirror of original Credits | Exact mirror of original Debits | Original excluded (`status='reversed'`) | Cancels original |

## Accounting Separation: Loans vs. Accounts vs. Projects

- **Loan (`debts` + `debt_allocations`)**: Source of financing and personal liability (`Personal Payables`). Receiving a loan across multiple accounts creates **one** debt record and **one** balanced journal entry (`DR Account_1 .. Account_N / CR Personal Payables`).
- **Financial Account (`accounts`)**: Actual location of available cash/bank/wallet funds.
- **Project (`projects`)**: Pure cost-tracking dimension. A project holds no money, generates no balance or transfer, and is strictly restricted to `expense` journal entries via PostgreSQL check constraint `journal_entries_project_expense_only`. Loan proceeds and loan repayments can never be classified as project expenses, and project expenses never alter loan balances.

## Net Worth & Cash Flow Formulas (Single Currency)

- **Account Assets** = $\sum \max(\text{balance}, 0)$ across active accounts included in Net Worth
- **Account Liabilities** = $\sum |\min(\text{balance}, 0)|$ (captures both Credit Card debt and Bank overdrafts)
- **Total Assets** = Account Assets + Open Personal Receivables (*Money Owed to Me*)
- **Total Liabilities** = Account Liabilities + Open Personal Payables (*Money I Owe*)
- **Net Worth** = Total Assets − Total Liabilities
- **Period Income** = $\sum \text{amount}$ where `entry_type = 'income'` and `status = 'posted'`
- **Period Expenses** = $\sum \text{amount}$ (`expense`) + $\sum \text{fee\_amount}$ (`transfer`) where `status = 'posted'`
- **Net Cash Flow** = Period Income − Period Expenses
