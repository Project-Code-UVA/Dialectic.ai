# Dialectic.ai

Live debate moderation: transcription, fact-checking and fallacy detection for
conversations between two people.

## Getting started

1. Install [Node.js 24](https://nodejs.org/) and [uv](https://docs.astral.sh/uv/getting-started/installation/).
   Windows: also turn on Developer Mode and run `git config --global core.symlinks true`
   before cloning (see `docs/ai/README.md`).
2. Clone the repo, then from the repo root run `python3 scripts/setup-ai.py`
   (`python` on Windows).
3. Frontend: `cd web`, copy `.env.example` to `.env.local`, fill it in, then
   `npm install` and `npm run dev`.
4. Backend: `cd api`, copy `.env.example` to `.env`, fill it in (Hani shares the team
   keys), then `uv sync` and `uv run uvicorn app.main:app --reload`.
5. Open your AI tool in the repo root and log in to the `supabase`, `vercel` and `render`
   MCP servers when it asks. `vercel` and `render` show our project only to Hani until
   those accounts are upgraded (see `docs/ai/README.md`).

Rules for humans and agents: `AGENTS.md`. Architecture and roadmap:
`docs/architecture.md`. AI tooling: `docs/ai/README.md`.

## Contributors
- Hani Moudarres
- Michael Zhang
- Samhith Sarva
- Medhansh Verma
- Samanvi Thirunagar
