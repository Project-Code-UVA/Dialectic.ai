# AI tooling setup (Claude Code, Codex, Cursor)

This repo is set up so everyone can use Claude Code, Codex or Cursor against the same
rules, skills and MCP servers, on Mac and Windows. Anything merged to `main` (through a
PR) reaches the whole team on their next pull.

## Adding a new tool for the team

| You found...                  | Where it goes                                                        | Reaches                       |
| ----------------------------- | -------------------------------------------------------------------- | ----------------------------- |
| An MCP server                 | `.ai/mcp.servers.json`, then `python3 scripts/sync-mcp.py`           | Claude Code, Codex, Cursor    |
| A skill                       | `.agents/skills/<name>/SKILL.md`                                     | Claude Code, Codex, Cursor    |
| A Claude Code plugin          | `.claude/settings.json` (`extraKnownMarketplaces` + `enabledPlugins`) | Claude Code only              |
| A Codex plugin                | `.ai/codex-plugins.json`                                             | Codex only                    |
| A Cursor plugin               | `.cursor/settings.json` (`plugins`)                                  | Cursor only                   |
| Project rules                 | `AGENTS.md`                                                          | Claude Code, Codex, Cursor    |

The easiest way: ask your AI to "use the add-shared-tool skill to add <thing>". It
follows the steps in `.agents/skills/add-shared-tool/SKILL.md`. Then review the diff,
commit the source change plus every generated file together on a branch, and open a PR.
After it merges, everyone pulls and runs `dev setup`, which finds the new tool by itself.

Third-party skills are always installed with `npx skills add <owner/repo>`, which
records their source, commit and hash in `skills-lock.json`. Never edit that file or
the installed skill files by hand; `npx skills ls` shows any drift as "modified".
Update them with `npx skills update --project` and review the diff like any other
change: skills run with full agent permissions. Skills written for this repo, or forked
and changed (`grill-me`, `add-shared-tool`), stay out of the lock so an update can
never overwrite them.

Every skill that came from someone else has its license in `.agents/licenses/<skill>.txt`,
because the licenses require us to keep that text with our copy. They aren't in the skill's
own folder because updates replace that folder. The weekly PR keeps them current, and CI
fails if one is missing. `.agents/licenses/README.md` says what to do for each kind of skill.

Plugins are different per tool:

- **Claude Code** can load plugins straight from the committed `.claude/settings.json`.
  `dev setup` installs them. `ref` in that file pins each source to one reviewed commit, and
  `dev update` moves people to it.
- **Codex** installs plugins per person, for all of their projects. The ones the team uses
  are listed in `.ai/codex-plugins.json`, and `./dev.sh setup` installs them.
- **Cursor** project plugins are listed in `.cursor/settings.json`. After a pull,
  reload the Cursor window. A team marketplace in the Cursor dashboard is still
  available on Teams and Enterprise plans.

If a plugin ships skills or an MCP server, add those through the skill/MCP rows above so
all three tools get them.

## Layout

```
AGENTS.md                      Project rules, single source of truth (all three tools)
CLAUDE.md                      One line: @AGENTS.md  (Claude Code reads CLAUDE.md, not AGENTS.md)
CLAUDE.local.md                Your personal Claude overrides (gitignored)

.ai/mcp.servers.json           The ONLY place MCP servers are defined
scripts/sync-mcp.py            Generates the three MCP configs; --check mode for CI
scripts/setup-ai.py            One-time setup: skills symlink, .gitignore, .gitattributes
dev.sh                         Setup, status, sign-in, start and check commands
scripts/test_dev_sh.py         Tests for dev.sh
scripts/bump-shared-tools.py   Moves the shared versions Dependabot can't read
scripts/check-rls.sql          Fails CI if the Supabase Data API could reach any data
scripts/check-ci-wiring.py     Fails CI if a job isn't covered by the ci-passed gate
.github/workflows/ci.yml       All PR checks, plus the ci-passed gate

.agents/skills/<name>/SKILL.md Shared skills (Codex and Cursor read this directly)
.agents/licenses/<name>.txt    Licenses of the skills we got from others
skills-lock.json               Source and commit of skills installed with `npx skills add`
.claude/skills                 Symlink -> ../.agents/skills (so Claude Code finds them)
.claude/settings.json          Claude team permissions, hooks and plugins
.claude/settings.local.json    Your personal Claude permissions (gitignored)
.cursor/settings.json          Cursor project plugins

.mcp.json                      GENERATED: Claude Code MCP servers
.cursor/mcp.json               GENERATED: Cursor MCP servers
.codex/config.toml             Codex settings; MCP block at the bottom is GENERATED
.ai/codex-plugins.json         Codex plugins the team uses, and their versions
```

## Where to edit what

| To change...                | Edit this                                                  | Never edit by hand                                                            |
| --------------------------- | ---------------------------------------------------------- | ----------------------------------------------------------------------------- |
| Project rules / conventions | `AGENTS.md`                                                | `CLAUDE.md` (CI enforces that it only contains `@AGENTS.md`)                  |
| A shared skill              | `.agents/skills/<name>/SKILL.md`                           | anything under `.claude/skills/` (it is a symlink)                            |
| An MCP server               | `.ai/mcp.servers.json`, then `python3 scripts/sync-mcp.py` | `.mcp.json`, `.cursor/mcp.json`, the generated block in `.codex/config.toml`  |
| Claude permissions / plugins| `.claude/settings.json`                                    |                                                                               |
| Cursor project plugins      | `.cursor/settings.json`                                    |                                                                               |
| Codex-only settings         | `.codex/config.toml` (above the generated block)           |                                                                               |
| Codex plugins               | `.ai/codex-plugins.json`                                   |                                                                               |
| Your personal preferences   | `CLAUDE.local.md`, or each tool's user-level config        |                                                                               |

Keep shared skills portable: the `SKILL.md` frontmatter should have only `name` and
`description`, and any scripts inside a skill should be Python or Node, not bash.

## One-time setup (each person)

Run `./dev.sh setup` from the repo root (see the root `README.md`). It does everything in
this section and the "First-use steps" below. It reads the server list from
`.ai/mcp.servers.json` and the plugin lists from `.claude/settings.json`,
`.cursor/settings.json` and `.ai/codex-plugins.json`, so new ones are picked up without
changing the script. The manual steps are here in case it can't.

Everyone needs Node.js (the version under `engines` in `web/package.json`), Python 3 and
[uv](https://docs.astral.sh/uv/). On Mac/Linux the Python command is `python3`; on Windows it
is `python` (or `py`).

**Mac / Linux:** `python3 scripts/setup-ai.py`, then `python3 scripts/sync-mcp.py`.

**Windows:**

1. Turn on Developer Mode (Settings > System > For developers).
2. Run `git config --global core.symlinks true`.
3. Clone the repo after steps 1 and 2. If you cloned earlier, delete `.claude/skills`
   and run `git checkout -- .claude/skills`.
4. Check: `dir .claude` should list `skills` as `<SYMLINKD>`. If it is a small file,
   Claude Code will not see the shared skills.

(Whoever creates this setup the first time runs `python3 scripts/setup-ai.py` on a
Mac/Linux machine or a Windows machine with Developer Mode, then `git add`s everything
including `.claude/skills`. Git stores it as a symlink.)

## MCP servers

All shared servers live in `.ai/mcp.servers.json`.

| Server       | What it reaches                                      | Claude Code | Cursor    | Codex     |
| ------------ | ---------------------------------------------------- | ----------- | --------- | --------- |
| `playwright` | A local browser; pinned to one version               | generated   | generated | generated |
| `vercel`     | Your Vercel account; can read and write              | generated   | generated | generated |
| `supabase`   | Only the dev project, read-only                      | generated   | generated | generated |
| `render`     | Your Render workspace; can read and write            | generated   | generated | generated |

**`vercel` and `render` only work fully for Hani for now.** Both team accounts are on free
plans that allow one member, so teammates' logins succeed but show their own (empty)
accounts, not our project. Until the plans change, teammates get Vercel's documentation
search from `vercel` and nothing useful from `render`; the Vercel comment on each PR still
shows its build. To change that:

- Render: upgrade the workspace to Pro ($25/month flat, unlimited members), planned for
  alpha, then invite everyone.
- Vercel: upgrade the team to Pro ($20/month). Viewer seats are free and give read-only
  access to deployments; each extra Developer seat is $20/month.

Keep MCP package versions pinned. Bump them in a PR so the whole team moves together and
the change gets reviewed. The Supabase URL is scoped with `project_ref` and
`read_only=true`: agents can inspect the schema, query data, read logs and generate
types, but every schema change goes through `supabase/migrations/` (see
`docs/architecture.md`). Never add the production project here.

Unlike the read-only Supabase server, `render` and `vercel` can write. Changing a Render
environment variable also redeploys the service, and Vercel's tools include domains,
firewall settings and purchases. Agents read freely and ask before they change anything
(see "When to ask" in `AGENTS.md`).

Render's OAuth has no dynamic client registration, so the entry uses `oauth_client_ids`:
the public client ID Render registered for each tool (`claude`, `cursor`, `codex`), the
same ones its official plugins use. They are not secrets. We use this instead of Render's
Claude Code plugin because that plugin's hook is a bash script, which fails on Windows.
Five of Render's skills (`render-blueprints`, `render-debug`, `render-env-vars`,
`render-monitor`, `render-web-services`) are installed from `render-oss/skills` and
tracked in `skills-lock.json`.

**Open Design isn't in the shared server list** because its paths are different on every
computer. `dev setup` connects it instead: see "Open Design" below.

First-use steps per person:

- **Vercel** uses OAuth. Claude Code: run `/mcp`, pick `vercel`, authenticate.
  Cursor: click "Needs login" next to the server. Codex: run `codex mcp login vercel`.
- **Supabase** uses OAuth with your own Supabase account, which must be a member of the
  team's Supabase org. No access token goes in the repo. Claude Code: run `/mcp`, pick
  `supabase`, authenticate. Cursor: click "Needs login" next to the server. Codex: run
  `codex mcp login supabase`. The `supabase` and `supabase-postgres-best-practices`
  skills are in `.agents/skills/`.
- **Render** uses OAuth with your own Render account (see the plan note above). Claude
  Code: run `/mcp`, pick `render`, authenticate. Cursor: click "Needs login" next to the
  server. Codex: run `codex mcp login render`. Then tell the agent "Set my Render
  workspace to <workspace name>"; it asks for this once per session.
- **Claude Code** asks for approval the first time it sees project-scoped servers in `.mcp.json`.
- **Codex** only reads a project's `.codex/config.toml` for projects you have marked as trusted.

`playwright` is launched through a small `node -e ...` launcher (visible in the generated
files). It exists because `npx` cannot be spawned directly on native Windows, and
wrapping it in `cmd /c` would break Mac. Don't "simplify" it away. Use `"wrap": true` for
any new server launched through `npx` or another shim.

If you previously installed Playwright, Vercel, Supabase or Render yourself
(`claude mcp add ...`, `codex mcp add ...`, a Claude Code or Cursor plugin, or Cursor
settings), remove your copy so the tool doesn't list the server twice. Render's own
plugins also bring their own copies of the Render skills.

Never put secret values in `.ai/mcp.servers.json`. List the variable NAME in `env_vars`
and have each person set it on their own computer; `dev status` names any that are missing.
Say where to get the key under "First-use steps" above. For a remote server whose OAuth
needs a pre-registered public client ID (like Render), set `oauth_client_ids` per tool.

## pstack

None of pstack's skills are copied into this repo. Each tool installs it as a plugin, and
`./dev.sh setup` does that for you:

| Tool        | Edition                                                | By hand                                                                                                                      |
| ----------- | ------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| Cursor      | Official, `pstack` from Cursor's marketplace           | Open this repo in Cursor. It downloads the plugins in `.cursor/settings.json`.                                               |
| Claude Code | Official, `pstack@cursor-plugins` from `cursor/plugins` | `dev setup`, because the version is a commit in `.claude/settings.json`                                                       |
| Codex       | Community port, `pstack@pstack-claude` from `michael-denyer/pstack-claude` | `dev setup`, because the version is in `.ai/codex-plugins.json`                                                              |

Cursor doesn't make a Codex edition. We chose this port over `Aqua-123/pstack-for-codex`
because it follows the current pstack release, is maintained daily and is tested on Windows.
Its instructions are rewritten for Codex's own tools and models.

- **Hook.** The port runs one script when a Codex session starts. It adds a reminder to use
  pstack for bigger tasks. Codex asks you to approve it first. To turn it off later, use
  `/hooks` in Codex.
- **Subagents.** Codex plugins can't register subagent types, so the port's skills start an
  ordinary Codex subagent and give it pstack's instructions.
- **Updating.** Claude Code stays on the commit in `.claude/settings.json`, and Codex on the
  version in `.ai/codex-plugins.json`. The weekly PR moves both. After it merges, everyone
  runs `dev update`. Cursor has no way to pin a plugin: it gets each update once Cursor's own
  team has reviewed it.
- **Two copies.** If you already had another pstack in Codex, its skills show up twice.
  Setup offers to remove it.

## Open Design

Our designs live in the [Open Design](https://open-design.ai/download/) desktop app (Mac and
Windows). `dev setup` helps you install it and connects Claude Code, Codex and Cursor to it, so
your agent can read the team's designs and make new ones. `dev status` shows whether the app
and each connection work, and `dev setup` repairs what doesn't.

**First use:** sign in to the app with the email address you were invited with, then pick the
team's workspace. Your agent sees the workspace that is selected in the app. After switching
workspaces, restart your agent.

| To...                      | Do this                                                                                     |
| -------------------------- | ------------------------------------------------------------------------------------------- |
| See the team's designs     | Open the project in the app, or ask your agent: "list the Open Design projects"             |
| Build from a design        | Ask your agent: "use Open Design to read <project>, then build the <screen> screen"         |
| Suggest a change           | Comment on the design in the app. Agents can't comment                                      |
| Make your own design       | Create a project in the app, or ask your agent to create one in Open Design                 |
| Let the team see your work | In the app, set the project's visibility to workspace members                               |

Only the person who created a project can edit it, and that includes their agent. Everyone else
in the workspace can view and comment.

**How the connection survives updates.** Every Open Design update moves the app's files to a new
folder, which breaks the settings the app itself suggests. So setup writes a small launcher to
`~/.local/share/dialectic/open-design.mjs` and points each agent at that. The launcher finds the
newest version each time an agent starts, and opens the app in the background if it's closed.
Nothing needs updating by hand. The launcher's code is in `dev.sh`.

- Don't use the app's own "connect" button or snippet for these three agents: it replaces the
  launcher with a path that breaks later. If that happens, `dev status` says so.
- Codex users don't need the "OpenDesign" plugin from ChatGPT. It is a separate tool that
  builds its own app and can't open the team's designs.

## Updating shared versions

`dev update` brings one person's computer up to date and never edits shared files. Moving the
whole team to a newer version is a PR, and two of them open by themselves every week:

- **Dependabot:** web and API packages, and GitHub Actions.
- **The "Weekly tool updates" workflow:** skills (`skills-lock.json`), MCP servers pinned to
  an `npx` or `uvx` package version (`.ai/mcp.servers.json`), Claude Code plugins
  (`.claude/settings.json`), Codex plugins (`.ai/codex-plugins.json`), the Supabase CLI
  (`supabase/.cli-version`), Render's Python patch version (`render.yaml`) and the nvm that
  `dev setup` installs (`dev.sh`). Run it any time from the Actions tab, or run
  `python3 scripts/bump-shared-tools.py` to make the same changes in your branch.

Click **Approve workflows** on the second kind, because GitHub doesn't start CI on it
otherwise. Read what changed before merging: skills and plugins run with your agent's full
permissions.

Two versions only move when someone decides to. Each is set in one file that everything else
reads:

- **Node.js:** `engines` in `web/package.json`. CI, Vercel and `dev.sh` read it. Move
  `@types/node` to the same major version in that PR.
- **Python:** `api/.python-version`. CI, uv and the weekly workflow read it. Change
  `requires-python` in `api/pyproject.toml` and `PYTHON_VERSION` in `render.yaml` in that PR.

## Known quirks

- Cursor may list a skill twice (it reads both `.agents/skills/` and `.claude/skills/`).
- The Cursor CLI has had bugs with symlinked skills and project-level `.cursor/mcp.json`.
- Claude Code reads `AGENTS.md` only through the `@AGENTS.md` import in `CLAUDE.md`.

## CI

`.github/workflows/ci.yml` runs on every PR and push to `main`. Its jobs:

- `ai-config`: MCP configs match the source, `.claude/skills` is a committed symlink,
  `.claude/settings.json` is valid JSON, and `CLAUDE.md` contains only `@AGENTS.md`.
- `wire-config`: every job in `ci.yml` is listed in `ci-passed.needs`, and no other
  workflow runs on pull requests (`uv run scripts/check-ci-wiring.py`).
- `dev-script`, `dev-script-windows`: test `dev.sh` with fake tools and accounts, on the
  bash version macOS ships and on Windows. Several machines each run a share of the tests:
  `python3 scripts/test_dev_sh.py 2/4` runs the second quarter.
- `web`, `api`: lint, typecheck, format, tests and build. `web` runs them at the same time.
- `db`: applies all migrations to a throwaway Supabase, and checks row-level security and
  the order of new migrations. On a PR that changes nothing it reads, it stops early, because
  `main` already has that result. It always runs in full on `main`.
- `dependency-review`: fails a PR that adds or updates a package to a version with a known
  security hole. The run's Summary page on GitHub lists every such package; the job's log
  shows only the first.
- `ci-passed`: succeeds only if every job above succeeded. The "Main PR Ruleset" requires
  only this check, so a new job is enforced as soon as it is added to `needs`.

Dependency updates come from Dependabot (`.github/dependabot.yml`): one weekly PR each
for `web/`, `api/` and GitHub Actions with the minor and patch updates, a separate PR per
major version, and security fixes as soon as they are published. They go through the same
`ci-passed` gate and approval as any PR. The "Weekly tool updates" workflow covers what
Dependabot can't see.

Before pushing, the quick local checks are `python3 scripts/sync-mcp.py --check` and
`uv run scripts/check-ci-wiring.py`.
