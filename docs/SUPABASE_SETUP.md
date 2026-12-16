# Supabase Setup & Live Configuration

## Connected Project

- **Project Name**: `Mizan`
- **Project Ref**: `wfnpqxywslryoyxpniwa`
- **Region**: `eu-central-1`
- **Database Engine**: PostgreSQL 17.12 (`ACTIVE_HEALTHY`)
- **API URL**: `https://wfnpqxywslryoyxpniwa.supabase.co`

> **Security Note**: Client builds use only the public `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` (never `service_role`). All tables and storage buckets enforce strict Row Level Security.

## Deployed Backend Components

1. **Migrations Applied (6/6)**:
   - `0001_mizan_core_schema`
   - `0002_mizan_rls_and_storage`
   - `0003_mizan_ledger_rpcs`
   - `0004_mizan_debt_recurring_dashboard_rpcs`
   - `0005_mizan_analytics_rpcs`
   - `0006_mizan_fk_covering_indexes`
2. **Storage Bucket**:
   - `mizan-attachments` (`public: false`, 10 MB max, JPEG/PNG/WebP/PDF only, user-folder RLS policies).
3. **Edge Functions Deployed**:
   - `delete-account` (`ACTIVE`, `verify_jwt: true`): Authenticated self-service account & storage purge.
4. **Security Advisor Audit**:
   - Verified via Supabase `get_advisors(type: 'security')`: **0 security lints / warnings**.
