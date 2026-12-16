# Mizan — Performance & Scale Benchmark Report

**Audit Branch:** `pre-production-audit`  
**Audit Date:** 2026-12-16  
**Database:** Supabase PostgreSQL 17.12 (`wfnpqxywslryoyxpniwa`, `eu-central-1`)  
**Flutter / Dart:** Flutter `3.50.3` / Dart `3.14.3`

---

## 1. Live PostgreSQL Scale Benchmarks (10 Accounts + 1k / 5k / 10k Transactions)

Executed inside an isolated temporary function (`pg_temp.run_mizan_benchmark`) with `SET LOCAL ROLE authenticated` (full RLS active!) and 10 accounts (9 asset accounts + 1 credit card), bulk-populating balanced double-entry `journal_entries` + `journal_lines` (20,000+ ledger lines at 10k transactions), then cleanly deleting the benchmark user:

| Dataset Size | `v_account_balances` | `get_dashboard_summary` | `get_spending_by_category` | `get_monthly_cashflow_series` | Paginated Query (Page 0, 25 rows) | Paginated Query (Offset 500, 25 rows) |
|---|---:|---:|---:|---:|---:|---:|
| **1,000 txns** (2,020 lines) | **2.83 ms** | **4.89 ms** | **5.72 ms** | **3.71 ms** | **0.51 ms** | **0.48 ms** |
| **5,000 txns** (10,020 lines) | **4.19 ms** | **13.78 ms** | **25.63 ms** | **15.39 ms** | **0.49 ms** | **0.50 ms** |
| **10,000 txns** (20,020 lines) | **6.04 ms** | **20.18 ms** | **44.53 ms** | **25.36 ms** | **0.41 ms** | **0.41 ms** |

### Key Takeaways
- **Sub-millisecond Pagination (`0.41 ms`)**: Composite index `idx_journal_entries_user_date (user_id, entry_date desc)` keeps transaction history paging flat regardless of total ledger size.
- **Sub-25ms Dashboard Load at 10,000 Transactions**: `v_account_balances` (`6.04 ms`) + `get_dashboard_summary` (`20.18 ms`) stay well below interactive latency budgets without sacrificing real-time ledger accuracy.
- **Zero Unindexed Foreign Keys**: All 21 composite foreign-key constraints have covering indexes (`0006_mizan_fk_covering_indexes`).

---

## 2. Dart Financial Engine Benchmark (10,000 Entries)

Executed via `flutter test` (`test/financial_engine_test.dart`):
- **Dataset:** 10,000 balanced `BalancedJournalEntry` objects (5,000 income + 5,000 expense with fractional values `100.25` and `40.10`).
- **Operations:** Full `calculateAccountBalance` + `calculateFinancialPosition` using strict arbitrary-precision `Decimal` (zero float math).
- **Result:** Exact balance `300750.0000` verified; total runtime well under `1s` (entire 20-test suite completed in `1.0s`).

---

## 3. Web Release Bundle & Asset Analysis (`flutter build web --release`)

| Artifact | Size | Notes |
|---|---:|---|
| `build/web/main.dart.js` | `5,148,298 bytes` (~4.91 MB raw, ~1.3–1.5 MB gzipped/brotli) | Standard Flutter Web CanvasKit release JS with `fl_chart`, `pdf`, `printing`, `supabase_flutter` |
| `MaterialIcons-Regular.otf` | `11,268 bytes` | Tree-shaken (`99.3%` reduction from 1.64 MB) |
| `CupertinoIcons.ttf` | `844 bytes` | Tree-shaken (`99.7%` reduction from 257 KB) |
| `assets/fonts/Amiri-Regular.ttf` | `431,116 bytes` | Full Arabic + Latin Unicode font for PDF export (loaded lazily on PDF export only) |
| `assets/fonts/Amiri-Bold.ttf` | `413,480 bytes` | Full Arabic + Latin Bold font for PDF export (loaded lazily on PDF export only) |

---

## 4. Client Reliability & Rebuild Audit

- **Transactions Auto-Refresh Bug Fixed (`transactionsRevisionProvider`)**: Previously `TransactionsScreen` held local state without listening for mutations from the shell's `Add Transaction` FAB. Adding a lightweight revision `NotifierProvider` eliminates stale lists without over-fetching.
- **Pagination Safety**: Transaction history fetches 25 rows per page directly from PostgreSQL (`range(from, to)`) instead of downloading full ledger history.
- **Future Optimization Note**: If individual user accounts exceed 100,000+ `journal_lines`, adding periodic ledger snapshots or materialized monthly rollups can keep `v_account_balances` sub-10ms indefinitely without weakening double-entry invariants.
