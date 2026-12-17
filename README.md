<p align="center">
  <img src="assets/images/mizan_logo_full.png" alt="Mizan Logo" width="320" />
</p>

# Mizan — Account-Based Personal Finance Management Application

### تحميل تطبيق ميزان للأندرويد | Download Mizan for Android (APK)

> **رابط التحميل المباشر (Android APK):**
> **[تحميل Mizan.apk (أحدث إصدار) / Download Mizan.apk (Latest Release)](https://github.com/Abdullah-Sherif935/Mizan/releases/latest/download/Mizan.apk)**
>
> أو من صفحة الإصدارات: **[GitHub Releases](https://github.com/Abdullah-Sherif935/Mizan/releases/latest)**
>
> *(Android 6.0+ / API 23+ — بعد التحميل اضغط على الملف لتثبيته على جهازك)*

---

**Mizan** is a multi-platform (Android, iOS, Web) personal finance management application built with **Flutter**, **Dart**, **Riverpod**, **GoRouter**, **Material 3**, **SQLite** offline-first sync, and **Supabase (PostgreSQL + Auth + Private Storage + Edge Functions)**.

Its core differentiator is an **Account-Based Financial Management System** powered by a strict **Double-Entry Accounting Ledger** enforced both in Dart (`Decimal`, zero floating-point math) and in PostgreSQL (`NUMERIC(19,4)` + deferred balance-verification constraint triggers).

---

## Key Capabilities

- **Multi-Account Management**: Cash, Bank, Digital Wallet, Savings, Credit Card (liability), and Custom accounts with independent ledger-calculated balances, positive/negative balance (overdraft) support, credit limits, archiving, and per-account transaction history.
- **Double-Entry Financial Engine**: Atomic `Income`, `Expense`, `Transfer` (with optional fee; principal never inflates income/expenses), `Adjustment`, `Debt Lent`, `Debt Borrowed`, `Debt Repayment`, `Debt Collection`, and auditable `Reversal` entries (`Total Debits = Total Credits`).
- **Personal Debts**: Separate tracking of *Money I Owe* and *Money Owed to Me* with partial payments, remaining balances, payment history, and ledger integration without double-counting cash flow.
- **Executive Dashboard & Analytics**: Total Net Worth, Assets, Liabilities, Owed to Me, I Owe, Income, Expenses, Net Cash Flow, Monthly/Yearly switcher, Spending-by-Category donut chart, and Income-vs-Expenses bar chart.
- **Planning Tools**: Monthly & Category Budgets with alert thresholds, Idempotent Recurring Transactions (Salary, Rent, Bills, Subscriptions, Installments), Savings Goals, and Bilingual (EN/AR) Custom Categories.
- **Advanced Filtering & Exports**: Database-backed paginated transaction filtering (month, year, custom date range, account, type, category, min/max amount, text search, sorting), plus CSV & PDF report export.
- **Offline-First SQLite Queue**: Transactions save locally first with UUID idempotency keys, sync automatically on reconnection, retry transient failures, and surface conflicts without ever silently overwriting financial records.
- **Bilingual & Adaptive UX**: Full English (LTR) and Arabic (RTL) localization, Light & Dark Material 3 themes, privacy mode (hide balances), biometric lock support, and responsive Web/Desktop + Mobile layouts.

---

## Quick Start

1. Copy `.env.example` to `dart_defines.json` (or pass `--dart-define` flags). Never commit secrets or `service_role` keys.
2. Install dependencies:
   ```bash
   flutter pub get
   ```
3. Run on Web:
   ```bash
   flutter run -d chrome --dart-define=SUPABASE_URL=https://wfnpqxywslryoyxpniwa.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=<YOUR_PUBLISHABLE_KEY>
   ```
4. Run tests:
   ```bash
   flutter test
   ```

---

## Documentation Index

- [Architecture](docs/ARCHITECTURE.md)
- [Database Schema](docs/DATABASE_SCHEMA.md)
- [Financial Engine](docs/FINANCIAL_ENGINE.md)
- [Authentication Setup](docs/AUTHENTICATION_SETUP.md)
- [Supabase Setup](docs/SUPABASE_SETUP.md)
- [Offline Sync Strategy](docs/OFFLINE_SYNC.md)
- [Security & RLS Audit](docs/SECURITY.md)
- [Testing Guide](docs/TESTING.md)
- [Deployment Guide](docs/DEPLOYMENT.md)
- [Known Issues & Environment Limitations](docs/KNOWN_ISSUES.md)
- [**Final Implementation Report**](docs/FINAL_IMPLEMENTATION_REPORT.md)
- [**Pre-Production Audit Report**](docs/PRE_PRODUCTION_AUDIT_REPORT.md)
- [Accounting Validation Report](docs/ACCOUNTING_VALIDATION_REPORT.md)
- [Security Audit Report](docs/SECURITY_AUDIT_REPORT.md)
- [Performance Report](docs/PERFORMANCE_REPORT.md)
- [Production Release Checklist](docs/PRODUCTION_RELEASE_CHECKLIST.md)
- [Multi-Account Loan Allocation Report](docs/LOAN_ALLOCATION_IMPLEMENTATION_REPORT.md)
- [Project Cost Tracking Report](docs/PROJECT_COST_TRACKING_REPORT.md)
