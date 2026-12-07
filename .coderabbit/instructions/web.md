---
id: web-supabase-boundary
name: Web data boundary
paths:
  - "web/**"
---

The frontend uses Supabase only for login (`@supabase/ssr`). Flag any query of a Supabase table from `web/`.

`NEXT_PUBLIC_` variables ship to every browser. Flag a secret placed in a `NEXT_PUBLIC_` variable. A new frontend variable must also be listed in `web/.env.example`.
