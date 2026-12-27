---
name: add-shared-tool
description: Add a shared MCP server, skill or plugin to this repo so every teammate (Claude Code, Codex, Cursor; Mac and Windows) gets it once the PR merges into main. Use when the user wants to add, change or remove one of these shared tools.
---

# Add a shared tool to this repo

Pick the kind of tool, follow its steps, then run the checks at the bottom. Never edit
generated files by hand (`.mcp.json`, `.cursor/mcp.json`, the generated block in
`.codex/config.toml`). On Mac/Linux run Python as `python3`; on Windows as `python`.

`dev.sh` and its tests need no changes: `dev setup` and `dev status` read the files below.
Tell the user that teammates run `dev setup` after they pull. It installs what's new and
walks them through approvals and sign-ins.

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
   - Pin the version of an `npx` or `uvx` package (`<package>@1.2.3`). The weekly updater
     only moves pinned ones. It can't update other commands, such as `docker`; tell the user.
   - Never write secrets. A local server that needs a key lists the variable NAMES in
     `env_vars`; each person sets them on their own computer, and `dev status` names any that
     are missing. Tell the user which variables to set.
   - To skip a tool, set `"targets"`, e.g. `["claude", "cursor"]`.
2. Run `python3 scripts/sync-mcp.py` to regenerate all three config files.
3. If the server needs a login, a key or a local install, add a line to the "First-use
   steps" in `docs/ai/README.md`. For a key, say where to get it: `dev setup` sends people
   there.

## A skill (all three tools)

Do not touch `.claude/skills`; it is a symlink to `.agents/skills`.

**Published in a public repo (third-party):** always install it, never copy files in:
`npx skills add <owner/repo> --skill <name> --agent claude-code codex cursor -y`.
It lands in `.agents/skills/` and the CLI records its source, commit and hash in
`skills-lock.json`. Never edit that file by hand. Leave the installed files exactly as
they are; `npx skills ls` should show it as tracked, not modified. Read the skill before
committing: skills run with full agent permissions. Then run
`python3 scripts/bump-shared-tools.py --licenses`, which saves its license in
`.agents/licenses/`. If it finds none, tell the user: we may not be allowed to use the skill.

**Written for this repo (or a third-party skill you need to change):**
1. Create or edit `.agents/skills/<skill-name>/SKILL.md`. Frontmatter: only `name` and
   `description`. Put supporting files in `references/` or `scripts/` next to it.
2. Scripts inside a skill must be Python or Node, not bash, so they run on Windows.
3. If it came from a tracked skill, copy your edited folder somewhere safe, run
   `npx skills remove <name> -y` (deletes the files and its lock entry), then put your
   copy back. An update can then never overwrite your version.
4. If any of it came from someone else, save their license as `.agents/licenses/<name>.txt`,
   or keep the one that's there. If we wrote all of it, add the skill to the "Written by us"
   list in `.agents/licenses/README.md`. Ask the user if you can't tell.

## A Claude Code plugin (Claude Code only)

1. In `.claude/settings.json`, add the marketplace under `extraKnownMarketplaces`
   (keyed by the marketplace's own name) and the plugin under `enabledPlugins` as
   `"plugin-name@marketplace-name": true`. Example:
   `"extraKnownMarketplaces": {"acme": {"source": {"source": "github", "repo": "acme/plugins", "ref": "<commit>"}}}`
   and `"enabledPlugins": {"formatter@acme": true}`. `ref` is the full SHA of the commit you
   read, so nobody gets unreviewed changes. The weekly PR moves it.
2. Codex and Cursor do not pick up Claude plugins (see their sections below). If the plugin
   ships skills or an MCP server worth sharing, add those via the sections above too.

## A Codex plugin (Codex only)

1. Read the plugin's hooks and scripts first: they run on every teammate's computer.
2. In `.ai/codex-plugins.json`, add `"plugin-name@marketplace-name"` with its GitHub `repo`
   and `ref`, a release tag such as `v1.2.3` that matches the plugin's version. If the plugin
   has a hook, add `"hook": true` so `dev.sh` asks each person to approve it.
3. Tell the user: Codex installs plugins for all of a person's projects, not just this one.

## A Cursor plugin (Cursor only)

1. In `.cursor/settings.json`, enable the plugin under `plugins` with the marketplace
   plugin name. Example: `"plugins": {"pstack": {"enabled": true}}`.
2. Codex and Claude Code do not pick up Cursor plugins. If the plugin ships skills worth
   sharing, add those via the skill section too.

## Checks before committing

- `python3 scripts/sync-mcp.py --check` prints "MCP configs are in sync."
- `python3 scripts/test_dev_sh.py SharedToolTests` passes: `dev.sh` finds the new tool.
- Commit the source change and every generated file together on a branch named
  `<Name>/ai/<short-kebab-slug>`, push it, and open a PR into `main`.
