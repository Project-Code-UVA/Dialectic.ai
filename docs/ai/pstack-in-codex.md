# pstack in Codex

pstack is Cursor's plugin. Codex users get the official package from `cursor/plugins`, the
same one Claude Code uses, so its skills name Cursor's tools and models. In Codex, read this
page once per session before following a pstack skill, and ignore the skills' own link to the
Claude Code adapter. If something has no row here, skip it and say so.

## Tools

| pstack says | In Codex |
| --- | --- |
| `Task`, "spawn a subagent" | `spawn_agent`. Several calls in one response run in parallel. Names may only use lowercase letters, digits and underscores, so `comment_sicko`. |
| `subagent_type: generalPurpose` | The default agent |
| `poteto-agent`, `comment-sicko` | The agents with those names in `.codex/agents/`. If the spawn tool can't pick an agent by name, tell the subagent to read that agent's `.toml` file first. |
| `readonly: true` | Tell the subagent not to change files, and check `git status` afterward |
| `run_in_background` | Leave it out |
| `environment: "cloud"`, or a writer that needs isolation | Make a worktree with `git worktree add` and give the subagent its path |
| `resume` | Send the same subagent a follow-up, or start a new one with the earlier result |
| `AskQuestion` | Ask in plain text and wait |
| Todolist | `update_plan` |
| `/name`, or "the **name** skill" | Read that skill's `SKILL.md` and follow it. The user types `$pstack:name`. |

## Models

Never pass a `claude-*` or `gemini-*` model name: Codex can't run them. Leave the model out so
the subagent uses the session's model. When a skill wants a panel of different models, use
different Codex models if the spawn tool lets you choose one. Otherwise run the panel on one
model and say that it was less diverse. For an ending such as `-high` or `-xhigh`, pass it as
the reasoning effort if the tool accepts one.

`setup-pstack` writes a Cursor rule that Codex doesn't read, so it has no effect here.

## Paths

| pstack says | In Codex |
| --- | --- |
| `.cursor/skills/` | `.agents/skills/` |
| `.cursor/rules/*.mdc` | `AGENTS.md` |
| `~/.cursor/plugins/` | `~/.codex/plugins/cache/` |
| `~/.cursor/projects/<slug>/agent-transcripts/` | `~/.codex/sessions/`. Read only this repo's sessions. |

Codex has no Cursor Automations, Bugbot or Cursor cloud agents. Skip a step that needs one with
one line, `Skipped in Codex: <step>. <reason>.`, and go on.
