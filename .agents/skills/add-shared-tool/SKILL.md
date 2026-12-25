---
name: add-shared-tool
description: Add a shared MCP server, skill or plugin to this repo so every teammate (Claude Code, Codex, Cursor; Mac and Windows) gets it once the PR merges into main. Use when the user wants to add, change or remove one of these shared tools.
---

# Add a shared tool to this repo

Pick the kind of tool, follow its steps, then run the checks at the bottom. Never edit
generated files by hand (`.mcp.json`, `.cursor/mcp.json`, the generated block in
`.codex/config.toml`). On Mac/Linux run Python as `python3`; on Windows as `python`.

## An MCP server (all three tools)

1. Edit `.ai/mcp.servers.json` and add, change or remove the entry under `servers`.
   - `"type": "stdio"` (local command) needs `command` and `args`. Use the same
     arguments the vendor documents (e.g. `npx -y <package>` becomes `"command": "npx",
     "args": ["-y", "<package>"]`). Add `"wrap": true` when the command is `npx` or
     another shim so it also works on native Windows.
   - `"type": "http"` (remote server) needs `url`. If its OAuth has no dynamic client
     registration and the vendor documents a public client ID per tool, add
     `"oauth_client_ids": {"claude": "...", "cursor": "...", "codex": "..."}` (see the
     `render` entry). Never add a client secret.
   - Never write secrets. List variable NAMES in `env_vars`; each person sets them in
     their own environment, and tell the user which variables to set.
   - To skip a tool, set `"targets"`, e.g. `["claude", "cursor"]`.
2. Run `python3 scripts/sync-mcp.py` to regenerate all three config files.
3. If the server needs a login or a local install, add a line to the "First-use steps"
   in `docs/ai/README.md`.

## A skill (all three tools)

Do not touch `.claude/skills`; it is a symlink to `.agents/skills`.

**Published in a public repo (third-party):** always install it, never copy files in:
`npx skills add <owner/repo> --skill <name> --agent claude-code codex cursor -y`.
It lands in `.agents/skills/` and the CLI records its source, commit and hash in
`skills-lock.json`. Never edit that file by hand. Leave the installed files exactly as
they are; `npx skills ls` should show it as tracked, not modified. Read the skill before
committing: skills run with full agent permissions.

**Written for this repo (or a third-party skill you need to change):**
1. Create or edit `.agents/skills/<skill-name>/SKILL.md`. Frontmatter: only `name` and
   `description`. Put supporting files in `references/` or `scripts/` next to it.
2. Scripts inside a skill must be Python or Node, not bash, so they run on Windows.
3. If it came from a tracked skill, copy your edited folder somewhere safe, run
   `npx skills remove <name> -y` (deletes the files and its lock entry), then put your
   copy back. An update can then never overwrite your version.

## A Claude Code plugin (Claude Code only)

1. In `.claude/settings.json`, add the marketplace under `extraKnownMarketplaces`
   (keyed by the marketplace's own name) and the plugin under `enabledPlugins` as
   `"plugin-name@marketplace-name": true`. Example:
   `"extraKnownMarketplaces": {"acme": {"source": {"source": "github", "repo": "acme/plugins"}}}`
   and `"enabledPlugins": {"formatter@acme": true}`.
2. Tell the user: teammates see a trust prompt the first time they open the repo in
   Claude Code. If a plugin shows "enabled in project settings but isn't installed",
   they run `claude plugin install <plugin>@<marketplace> --scope project` once. If
   the install says the marketplace has not been added, run
   `CLAUDE_CODE_SYNC_PLUGIN_INSTALL=1 claude -p /usage`, then retry the install.
3. Codex and Cursor do not pick up Claude plugins (see their sections below). If the plugin ships skills or an MCP
   server worth sharing, add those via the sections above too.

## A Codex plugin (Codex only)

1. In `.codex/config.toml`, above the generated block, add
   `[plugins."plugin-name@marketplace-name"]` with `enabled = true` on the next line. The
   marketplace must be listed under `extraKnownMarketplaces` in `.claude/settings.json`,
   which is where `dev.sh` looks up its GitHub repo. Codex can read Claude marketplaces.
2. Codex plugins can't include subagents. Add each one the plugin needs as
   `.codex/agents/<name>.toml` with `name`, `description` and `developer_instructions`.
3. Tell the user: teammates run `./dev.sh setup` after they pull.

## A Cursor plugin (Cursor only)

1. In `.cursor/settings.json`, enable the plugin under `plugins` with the marketplace
   plugin name. Example: `"plugins": {"pstack": {"enabled": true}}`.
2. Tell the user: teammates reload the Cursor window after they pull. Codex and Claude
   Code do not pick up Cursor plugins. If the plugin ships skills worth sharing, add
   those via the skill section too.

## Checks before committing

- `python3 scripts/sync-mcp.py --check` prints "MCP configs are in sync."
- `.claude/settings.json` and `.cursor/settings.json` are still valid JSON.
- Commit the source change and every generated file together on a branch named
  `<Name>/ai/<short-kebab-slug>`, push it, and open a PR into `main`.
