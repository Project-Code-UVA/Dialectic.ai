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

- `web/`: Next.js 16, React 19, strict TypeScript, Tailwind CSS 4. Run from `web/`:
  `npm install`, `npm run dev`, `npm run lint`, `npm run typecheck`, `npm test`,
  `npm run format`, `npm run build`. Before changing Next.js code, read the guide in
  `web/node_modules/next/dist/docs/` (see `web/AGENTS.md`; `next dev` rewrites it, keep it).
- `api/`: FastAPI and PydanticAI on Python 3.14, managed by uv. Run from `api/`:
  `uv sync`, `uv run uvicorn app.main:app --reload`, `uv run pytest`,
  `uv run ruff check .`, `uv run ruff format .`.
- `supabase/`: database migrations. New one, from the repo root:
  `npx supabase@3.4.0 migration new <name>`.
- `dev.sh`: team setup and status (`./dev.sh help`). Keep it one file that runs on macOS's
  bash 3.2 and Windows Git Bash. Test with `python3 scripts/test_dev_sh.py`.
- Tests: Vitest and Testing Library in `web/__tests__/*.test.tsx`; pytest in
  `api/tests/test_*.py`. Add or update tests with every behavior change.

## Hard rules

- All data goes through FastAPI. The frontend uses Supabase only for login
  (`@supabase/ssr`) and never queries tables.
- Every table gets row-level security enabled with no policies, so the Supabase Data API
  exposes nothing.
- Schema changes only as new files in `supabase/migrations/`. Never change a hosted
  database directly (the Supabase MCP is read-only on purpose) and never edit a migration
  that is already on `main`.
- `NEXT_PUBLIC_` variables ship to every browser: never put secrets in them. Secrets go in
  `api/.env`. Keep `web/.env.example` and `api/.env.example` listing every variable; a new
 backend variable also goes in `render.yaml` `envVars` (secrets as `sync: false`); a new
 frontend variable must also be added in the Vercel project (tell Hani).
- Never print, log, commit or paste API keys or `.env` contents. The team shares keys.
- Never connect AI tools to the production database.
- The Render MCP can write. Use it to read logs, metrics and deploys; ask before changing
  environment variables (an update replaces the whole set), deploying or creating anything.
- Read AI models from settings (`CLAIM_MODEL`, `ANALYSIS_MODEL`); never hardcode a provider.
- Ask before adding a dependency, changing CI, or writing a migration that drops or
  rewrites data.
- Don't edit generated files by hand (see "AI tooling" below).

## Git

- Never commit to `main`: branch, push, open a PR. Only Hani (admin) pushes to `main`.
- Branch names: `<Name>/<type>/<short-kebab-slug>`, e.g.
  `Hani/ai/add-ai-forward-development-tools`. Capitalize your name the same way every time.
- A PR merges only when `ci-passed` is green. Every PR check is a job in
  `.github/workflows/ci.yml` and must be listed in `ci-passed.needs`.

## AI tooling

- To add a shared MCP server, skill, or plugin for any of the tools, use the `add-shared-tool` skill.
- Codex: before using a `pstack:` skill, read `docs/ai/pstack-in-codex.md`.
- Shared skills live in `.agents/skills/`. Add or change them there only.
- MCP servers are defined once in `.ai/mcp.servers.json`; run `python3 scripts/sync-mcp.py`
  (`python` on Windows) after editing it. `.mcp.json`, `.cursor/mcp.json` and the generated
  block in `.codex/config.toml` are generated: never edit them by hand.
- Full details: `docs/ai/README.md`.
