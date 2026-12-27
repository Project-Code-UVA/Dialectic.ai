# Project guide for AI coding agents

This file is the single source of truth for project rules. Claude Code (through
`CLAUDE.md`), Codex and Cursor all read it on every task, so keep it short. Edit this
file, never `CLAUDE.md`. Reasoning, roadmap and setup details live in
`docs/architecture.md`: read it before work on architecture, auth, the database or AI
models.

## Project

Dialectic.ai moderates live debates between two people. It transcribes both speakers,
fact-checks their claims against sources, flags logical fallacies and summarizes which
side the evidence supports. Web app first, mobile later.

## Layout and commands

- `web/`: Next.js, React, strict TypeScript, Tailwind CSS. Run from `web/`:
  `npm install`, `npm run dev`, `npm run lint`, `npm run typecheck`, `npm test`,
  `npm run format`, `npm run build`. Before changing Next.js code, read the guide in
  `web/node_modules/next/dist/docs/` (see `web/AGENTS.md`; `next dev` rewrites it, keep it).
- `api/`: FastAPI and PydanticAI, managed by uv. Run from `api/`:
  `uv sync`, `uv run uvicorn app.main:app --reload`, `uv run pytest`,
  `uv run ruff check .`, `uv run ruff format .`.
- `supabase/`: database migrations. New one, from the repo root:
  `npx supabase@$(cat supabase/.cli-version) migration new <name>`.
- `dev.sh`: team setup, status and updates (`./dev.sh help`). Keep it one file that runs on macOS's
  bash 3.2 and Windows Git Bash. Test with `python3 scripts/test_dev_sh.py`.
- Tests: Vitest and Testing Library in `web/__tests__/*.test.tsx`; pytest in
  `api/tests/test_*.py`. Add or update tests with every behavior change.

## Hard rules

If a skill or plugin says otherwise, this file wins.

- All data goes through FastAPI. The frontend uses Supabase only for login
  (`@supabase/ssr`) and never queries tables.
- Every table gets row-level security enabled with no policies, so the Supabase Data API
  exposes nothing. Don't add policies, even though the Supabase skills say to. Views,
  materialized views and `security definer` functions can get around row-level security;
  CI's `db` job catches those that do and prints the fix.
- Schema changes only as new files in `supabase/migrations/`. Never change a hosted
  database directly (the Supabase MCP is read-only on purpose) and never edit a migration
  that is already on `main`.
- `NEXT_PUBLIC_` variables ship to every browser: never put secrets in them. Secrets go in
  `api/.env`. Keep `web/.env.example` and `api/.env.example` listing every variable; a new
 backend variable also goes in `render.yaml` `envVars` (secrets as `sync: false`); a new
 frontend variable must also be added in the Vercel project (tell Hani).
- Never print, log, commit or paste API keys or `.env` contents, or put them in a tool
  call: a person types them into the dashboard. The team shares keys.
- Never turn off certificate checks (`rejectUnauthorized: false`, `verify=False`), even if
  an example does.
- Never connect AI tools to the production database.
- Read AI models from settings (`CLAIM_MODEL`, `ANALYSIS_MODEL`); never hardcode a provider.
- Don't edit generated files by hand (see "AI tooling" below).
- Don't write version numbers in docs, or a second time in code or CI: read them from the file
  that sets them ("Updating shared versions" in `docs/ai/README.md`).

## When to ask

Work on your own by default. On your own branch, do whatever the task needs without asking:
edit, install the locked packages, run, test, write migrations, commit, push and open the
PR. Reading logs, metrics, deploys and settings in Render, Vercel and Supabase is always
fine too.

Ask first, and say exactly what will change, unless the person already asked for it:

- Adding a dependency, changing CI, or a migration that drops or rewrites data.
- Merging a PR: `main` deploys by itself.
- Changing anything through the Render or Vercel MCP, such as environment variables,
  deploys, domains, settings or purchases. Those skip review and can reach the live app.
  Retrying a failed deploy of `main` is fine.

## Git

- Never commit to `main`: branch, push, open a PR. Only Hani (admin) pushes to `main`.
- Branch names: `<Name>/<type>/<short-kebab-slug>`, e.g.
  `Hani/ai/add-ai-forward-development-tools`. Capitalize your name the same way every time.
- A PR merges only when `ci-passed` is green. Every PR check is a job in
  `.github/workflows/ci.yml` and must be listed in `ci-passed.needs`.

## AI tooling

- To add a shared MCP server, skill, or plugin for any of the tools, use the `add-shared-tool` skill.
- Shared skills live in `.agents/skills/`. Add or change them there only. Every skill, however
  it's added, needs its license in `.agents/licenses/` or a line in that folder's `README.md`.
- MCP servers are defined once in `.ai/mcp.servers.json`; run `python3 scripts/sync-mcp.py`
  (`python` on Windows) after editing it. `.mcp.json`, `.cursor/mcp.json` and the generated
  block in `.codex/config.toml` are generated: never edit them by hand.
- Full details: `docs/ai/README.md`.
