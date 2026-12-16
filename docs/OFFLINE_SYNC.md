# Offline-First Persistence & Synchronization Strategy

Mizan implements a local-first persistence and queued synchronization architecture in `lib/features/sync/`.

## Storage Architecture

- **Android / iOS / Desktop & Tests**: Real SQLite database (`mizan_offline.db`) via `sqflite` (and `sqflite_common_ffi` in unit/desktop tests) containing:
  - `sync_queue`: FIFO ledger mutation queue indexed by `(user_id, status, created_at)` with unique `idempotency_key`.
  - `kv_cache`: Local cached snapshots (such as account lists) for instant offline rendering.
- **Flutter Web**: Seamless fallback to `SharedPreferences` JSON persistence so web builds retain offline queue durability without requiring native SQLite binaries.

## Write & Sync Lifecycle

1. **Local Save First**: When a user posts an Income, Expense, Transfer, Adjustment, Debt, or Debt Payment, `SyncEngine.enqueueAndTrySync` assigns a UUID `id` and UUID `idempotencyKey` and writes the operation to `sync_queue` (`status = 'pending'`) before touching the network.
2. **Immediate Attempt + Automatic Reconnection Drain**:
   - If online, the engine immediately invokes the corresponding atomic PostgreSQL RPC (`post_income`, `post_expense`, `post_transfer`, `post_adjustment`, `create_debt_entry`, `record_debt_payment`), passing `p_idempotency_key`.
   - `SyncController` subscribes to `connectivity_plus` (`onConnectivityChanged`) and automatically drains pending/retryable operations in FIFO order when connectivity returns.
3. **Duplicate Prevention (Idempotency)**:
   - PostgreSQL enforces a unique index `idx_journal_entries_idempotency` on `(user_id, idempotency_key)`.
   - Every ledger RPC checks for an existing entry matching `p_idempotency_key` and returns it idempotently instead of inserting a duplicate.
4. **Retry Handling**:
   - Transient network errors increment `retry_count` and keep the operation in `failed` status up to `maxRetries = 5`.
5. **Conflict Detection (No Silent Overwrites)**:
   - Business/accounting integrity errors (e.g., debt overpayment, currency mismatch, missing/archived account, double-entry constraint violation, FK violation `23503`, check violation `23514`) transition the operation to `status = 'conflict'`.
   - Conflicts are surfaced in the global `SyncStatusBanner` and in **Settings -> Offline Sync Queue** so the user explicitly reviews and resolves or discards them without silently mutating historical ledger records.
