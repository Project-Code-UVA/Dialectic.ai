---
id: supabase-migrations
name: Supabase migrations
paths:
  - "supabase/migrations/**"
---

Schema changes are new files in `supabase/migrations/` only. Flag an edit to a migration that is already on `main`. Flag a migration that drops or rewrites existing data.

Every new table needs row-level security enabled and no policies. The Supabase Data API must expose nothing. Do not connect AI tools to the production database.
