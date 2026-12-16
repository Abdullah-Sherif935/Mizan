# Mizan System Architecture

## Architectural Style

Mizan follows a **Feature-First Clean Architecture** separating presentation, domain accounting rules, data access, core infrastructure, and shared design components:

```text
lib/
├── main.dart                     # App bootstrap & Supabase initialization
├── app.dart                      # MaterialApp.router, theme, EN/AR RTL, auth bootstrap listener
├── core/
│   ├── config/                   # AppConfig (--dart-define), SupabaseClient provider
│   ├── l10n/                     # AppLocalizations (English LTR & Arabic RTL)
│   ├── router/                   # GoRouter with auth redirect guard & stateful shell branches
│   ├── security/                 # FlutterSecureStorage & LocalAuthentication wrappers
│   └── theme/                    # Material 3 AppColors & AppTheme (Plus Jakarta Sans / Cairo)
├── domain/
│   └── financial_engine/         # Centralized Double-Entry Engine (Money, LedgerLine, FinancialEngine)
├── features/
│   ├── auth/                     # Google Sign-In (Android/iOS/Web), Email auth, Delete Account
│   ├── accounts/                 # Financial accounts CRUD, archive, detail history
│   ├── transactions/             # Income/Expense/Transfer/Adjustment, advanced filters, reversals, attachments
│   ├── debts/                    # Personal debts (i_owe / owed_to_me), partial payments, history
│   ├── dashboard/                # Net worth, assets/liabilities, cashflow KPIs & fl_chart visualizations
│   ├── budgets/                  # Monthly & category budgets with spending progress & alerts
│   ├── recurring/                # Idempotent recurring rules & due processor
│   ├── savings_goals/            # Target savings goals with progress tracking
│   ├── categories/               # Default bilingual + custom categories
│   ├── reports/                  # Analytics hub, CSV export, PDF report generation
│   ├── settings/                 # Theme, locale, currency, privacy mode, sync queue, account deletion
│   └── sync/                     # SQLite LocalDatabase & offline-first SyncEngine
└── shared/
    └── widgets/                  # MizanShellScaffold (responsive Rail/Bar), MizanCard, AmountText, dialogs
```

## Layer Responsibilities

1. **Presentation Layer**: Stateless/Consumer Flutter widgets and Riverpod providers. Contains **zero** accounting arithmetic or SQL queries.
2. **Domain Layer**: `lib/domain/financial_engine/` centralizes all arbitrary-precision `Decimal` monetary arithmetic (`Money`), currency isolation (`CurrencyMismatchException`), and balanced double-entry construction (`FinancialEngine`).
3. **Data Layer**: Feature repositories talk to Supabase PostgREST, PostgreSQL RPCs, Storage, Edge Functions, and `LocalDatabase`/`SyncEngine`.
4. **Database Accounting Authority**: PostgreSQL enforces double-entry balance (`trg_verify_journal_entry_balance`), composite user-ownership foreign keys, `SECURITY INVOKER` atomic RPCs, and Row Level Security on every table and view.

## Navigation & Responsive Layout

- **Mobile (< 840px)**: Bottom `NavigationBar` (5 primary tabs: Home, Accounts, Transactions, Debts, Reports) + extended `Add Transaction` FAB.
- **Tablet / Web / Desktop (>= 840px)**: Persistent `NavigationRail` (automatically extended at `>= 1150px`) with quick `Add Transaction` action and Settings shortcut.
- **Route Protection**: GoRouter watches `currentUserProvider` and automatically redirects unauthenticated sessions to `/sign-in`.
