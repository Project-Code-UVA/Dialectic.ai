# Dialectic.ai

Live debate moderation: transcription, fact-checking and fallacy detection for
conversations between two people.

## Getting started

1. **Windows only:** install [Git for Windows](https://git-scm.com/downloads/win) and turn
   on Developer Mode (Settings > System > For developers).
2. Clone the repo.
3. From the repo root, run the setup. On Windows, use Git Bash the first time (right-click
   the folder > Open Git Bash here).

   ```bash
   ./dev.sh setup
   ```

It asks which coding agents you use (Claude Code, Codex, Cursor), checks what you already
have, shows one list of what it will install, then opens each sign-in page in your browser.
Tools you already have are not reinstalled. You can stop with Ctrl+C and run it again: it
only does what's left, and says so if you're already set up.

You need to be in the GitHub repo and the Supabase org first, and you'll need the database
password: ask Hani for all three. `vercel` and `render` show our project only to Hani until
those accounts are upgraded, but sign in now so you're ready.

## The `dev` command

Setup offers to add a `dev` command that works anywhere inside the repo. Open a new terminal
afterward. On Windows it works in PowerShell, Command Prompt and Git Bash. Without it, use
`./dev.sh` in place of `dev`.

| Command               | What it does                                                         |
| --------------------- | -------------------------------------------------------------------- |
| `dev setup`           | Checks everything, installs what's missing and signs you in          |
| `dev status`          | Shows what's ready and what isn't; changes nothing                   |
| `dev login`           | Signs in to any service you're not connected to                      |
| `dev login <service>` | Signs in to one service again, such as `dev login supabase`          |
| `dev start`           | Runs the web app (port 3000) and the API (port 8000); Ctrl+C stops both |
| `dev check`           | Runs CI's web, API and config checks before you push                 |
| `dev help`            | Lists the commands                                                   |

| Option                 | What it does                                                         |
| ---------------------- | -------------------------------------------------------------------- |
| `--agent claude,codex` | Chooses agents without the menu (`claude`, `codex`, `cursor`)        |
| `--change-agents`      | Shows the agent menu again during setup                              |
| `--yes`                | Says yes to installs without asking; sign-ins still need you         |

Setup never asks for keys or prints them. It creates `web/.env.local` and `api/.env`, tells
you which values are blank and opens the page where you find them. Blank AI keys are only a
warning until the team has them.

To remove the command, delete the block marked `dialectic dev command` from your shell
profile. On Windows, also delete `%LOCALAPPDATA%\Microsoft\WindowsApps\dev.cmd`.

Rules for humans and agents: `AGENTS.md`. Architecture and roadmap:
`docs/architecture.md`. AI tooling: `docs/ai/README.md`.

## Contributors
- Hani Moudarres
- Michael Zhang
- Samhith Sarva
- Medhansh Verma
- Samanvi Thirunagar
