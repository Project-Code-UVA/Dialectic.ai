# Dialectic.ai architecture and roadmap

Agents: this file is not loaded automatically. `AGENTS.md` holds the hard rules; this
file explains them and records the plan. Keep it current when a decision changes.

## Stack

| Layer          | Choice                                    | Notes                                              |
| -------------- | ----------------------------------------- | -------------------------------------------------- |
| Frontend       | Next.js, React, TypeScript (`web/`)       | Hosted on Vercel                                   |
| Backend        | Python, FastAPI, PydanticAI (`api/`)      | Hosted on Render, which runs Python natively       |
| Database, auth | Supabase (Postgres + Supabase Auth)       | Dev project `gpfgnpnzwwdwcfbdrqcw`                 |
| AI models      | AWS Bedrock, Gemini as fallback           | Two models; see "AI models"                        |
| Transcription  | AssemblyAI Streaming                      | Speaker diarization                                |
| Sources        | Exa Search                                | Retrieval for fact-checking                        |
| Mobile         | Planned, stack undecided                  | Will use the same FastAPI API and Supabase Auth    |

## Data access: everything goes through FastAPI

The browser uses Supabase only to sign users in. All reads and writes go through
FastAPI, which checks the user's Supabase login token on every request and is the only
code that touches the database or holds secrets.

Why: Supabase's Data API lets the browser query any exposed table, and the only thing
protecting each table is row-level security policies that someone has to write
correctly. One missing policy leaks a table. With every table set to row-level security
on and no policies, a mistake exposes nothing, and authorization lives in one place, in
Python. Mobile uses the same API. Supabase stays "Postgres plus login", which is also
the easiest setup to move away from.

Cost: if a feature ever needs the browser to subscribe to database changes directly
(Supabase Realtime), that one table needs reviewed policies. Live transcripts will
likely stream through FastAPI anyway, since it sits between AssemblyAI and the models.

## AI models

The backend reads two model settings, so switching provider is a config change:

- `CLAIM_MODEL`: small and fast, picks out claims and evidence.
- `ANALYSIS_MODEL`: large, compares evidence with sources and writes the summary.

Plan: use AWS Bedrock if the $200 AWS credits cover the models we want (check in the
AWS console: third-party models such as Claude are billed through AWS Marketplace,
which promotional credits may not cover; Amazon's Nova models are covered). Otherwise
use the Gemini API. At alpha, compare candidate models on sample debates with
`pydantic_evals` before settling.

## Frontend hosting (Vercel)

The Vercel project `dialectic-ai` builds `web/` (Root Directory `web`). The Node.js
version comes from `engines` in `web/package.json`.

- Production: every push to `main` deploys to `https://dialectic-ai-zeta.vercel.app`.
  (`dialectic-ai.vercel.app` belongs to someone else.)
- Previews: every PR that changes `web/` gets its own URL ending in
  `-dialectic1.vercel.app`. Vercel's PR check isn't part of `ci-passed`.
- Environment variables: the three in `web/.env.example`, set in the Vercel dashboard for
  Production and Preview. They are built into the site, so redeploy after changing one.
- Render's `CORS_ORIGINS` allows the production URL. Previews can't call the API yet;
  when the frontend starts calling it, add a pattern-based CORS setting for them.
- Supabase Auth > URL Configuration: Site URL is the production URL; redirect URLs are
  `http://localhost:3000/**`, the production URL with `/**`, and
  `https://*-dialectic1.vercel.app/**` for previews.
- Plan: Hobby, Hani's account. It works because the repo is public: Hobby can't deploy
  private organization repos. A Hobby team has one member, so teammates can open preview
  links only while Vercel Authentication is off (Settings > Deployment Protection), and
  the `vercel` MCP shows the project only to Hani. Pro ($20/month, free read-only Viewer
  seats) would let teammates in.

## Backend hosting (Render)

FastAPI runs on Render as an always-running web service, defined in `render.yaml` at the
repo root. Vercel can't host it: its functions are short-lived and can't hold the long
WebSocket connections a live debate needs (browser audio in, claims and fact-checks out).

- Render builds from `api/` with `uv sync --locked --no-dev` and starts the same uvicorn
  command the CI `api` job tests. It checks `/health` before sending traffic to a new
  deploy.
- It deploys a commit on `main` only after that commit's GitHub checks pass, and only
  when files under `api/` changed. Region: Virginia, next to Supabase.
- Secrets are entered once in the Render dashboard (`sync: false` in `render.yaml`).
  `CORS_ORIGINS` lists the frontend URLs allowed to call the API.
- Plan: **Free** until alpha. It sleeps after 15 minutes without traffic and takes about a
  minute to wake. 750 free hours a month is more than one service can use, so it never
  runs out. Switch to **Starter** ($7/month, always on) before the first outside testers,
  because a sleeping server would stall a live debate.
- The account is Hani's. Developers run the API locally; the Render service is the shared
  deployed copy. A free (Hobby) Render workspace allows one member, so teammates can't
  be invited until it is upgraded to Pro ($25/month flat, unlimited members). Until then
  the `render` MCP shows the service only to Hani. Upgrade at alpha, together with Starter.

## Accounts and keys

- AWS: one account owned by Hani. Each developer gets their own IAM user and Bedrock API
  key in it, so usage is traceable and one person can be removed without breaking
  everyone. The free plan closes the account after 6 months unless it is upgraded to the
  paid plan, so upgrade by month 5 (leftover credits carry over).
- AssemblyAI and Exa: one team account each, owned by Hani. The keys are shared.
- Sharing: Hani sends each key through a one-time link that expires after it is opened.
  Never paste keys into chat or commit them. When someone leaves the team, rotate the
  shared keys and delete their IAM user.
- Templates: `web/.env.example` (public values only) and `api/.env.example` (secrets).

## Database workflow

- Migrations live in `supabase/migrations/`. Agents write them; the `supabase` and
  `supabase-postgres-best-practices` skills cover the format.
- Every PR that changes `supabase/`, and every push to `main`: the `db` CI job applies all
  migrations to a throwaway Supabase on the CI runner and lints them. It fails if the Data
  API could reach anything: a table without row-level security or with a policy, or a view,
  materialized view or `security definer` function that gets around it. It also fails if a
  new migration is older than one on `main`, because Supabase won't deploy those out of
  order. The error says how to fix it. No secrets, no hosted database.
- Keep one migration file per PR and edit it freely until it merges: CI rebuilds the
  database from scratch each time. After that it's final, and the next change is a new file.
- Merge to `main`: `.github/workflows/db-deploy.yml` pushes new migrations to the dev
  project. It reads `SUPABASE_DB_URL` from the `dev` GitHub Environment, which only
  releases it to workflows on `main`. It uses a database connection string, not a
  Supabase account token, so it can reach only that one database. It can also be run by
  hand from the Actions tab.
- AI tools connect to the dev project through the Supabase MCP in read-only mode.
- Supabase pauses free projects after about a week without activity; a deploy fails while
  the project is paused. Restore it from the dashboard and re-run the workflow.

## Login by stage

| Stage           | Who signs in                       | Login setup                                                                 |
| --------------- | ---------------------------------- | --------------------------------------------------------------------------- |
| MVP             | The 6 developers                   | Email one-time codes, Supabase's built-in email sender                      |
| Alpha           | Developers and a few testers       | Add Google sign-in; switch to a custom email sender (e.g. Resend free tier) |
| Pilot           | 5 pairs, production database       | Turn off open sign-ups; invite the 10 participants by email                 |
| Beta            | UVA students                       | Open sign-ups limited to `@virginia.edu` emails                             |
| Public + mobile | Anyone                             | Remove the UVA limit; add Sign in with Apple (App Store rule)               |

Supabase's built-in sender only delivers to members of the Supabase org and has a low
hourly limit, which is why it is fine for the MVP and must be replaced at alpha.

## Roadmap

MVP, alpha, pilot, beta, public release (web, then iOS and Android).

- **MVP:** no Docker on developer machines. Everyone develops against the hosted dev
  project; schema changes are tested by CI.
- **Alpha:** add Docker: a local Supabase per developer (`supabase start`) and containers
  for consistent local setup. Google sign-in and a custom email sender. Model evaluation.
  Render service on the Starter plan, workspace on Pro, then invite the team (the `render`
  MCP is already configured).
- **Before the pilot:** create the production database (checklist below). Invite-only sign-ups.
  Hide FastAPI's public API docs in production: `/docs`, `/redoc` and `/openapi.json` are
  live on Render today. Pass `docs_url=None, redoc_url=None, openapi_url=None` to
  `FastAPI(...)` when a production setting is on, so local dev keeps them.
- **Beta:** `@virginia.edu` sign-ups.
- **Public:** mobile apps, Sign in with Apple.

### Production database checklist (before the pilot, about 30 minutes)

The dev project stays the dev project. Production is a second, separate project that
receives the same migration files after they have been merged and deployed to dev.

1. Supabase dashboard: create a second project in the same org (the free plan allows two
   active projects). Save its database password.
2. GitHub: Settings > Environments > New environment `production`. Limit it to the `main`
   branch, optionally require Hani's approval, and add secret `SUPABASE_DB_URL` with the
   new project's session pooler connection string.
3. Add a `deploy-production` job to `db-deploy.yml` that runs only on `workflow_dispatch`,
   uses `environment: production` and runs the same `supabase db push` steps.
4. Run it from the Actions tab. Afterward, promote by fixing things in dev, merging the
   migration, then running the production job again.
5. Point the production deploys of `web/` and `api/` at the new project's keys. Never add
   the production project to `.ai/mcp.servers.json`.
