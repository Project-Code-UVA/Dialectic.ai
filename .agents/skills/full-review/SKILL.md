---
name: full-review
description: Run one combined review of the current change with ponytail, pstack, and thermo-nuclear-code-quality-review. Use for a full review, full code review, team review, or a request to review with ponytail, pstack, and thermo-nuclear together.
---

# Full review

Review the change the user names. If they name nothing, review the current branch against `main`, including uncommitted changes. Do not edit code. Return one combined report.

## Passes

A full review means all three of these passes ran. For each one, open the `SKILL.md` file at the path below, read it in full and follow it. Don't call them as skills: two are marked so that only a person can start them, and the call is refused. The user already started all three by asking for a full review, so that mark is never a reason to skip a pass.

1. **Ponytail.** Follow `.agents/skills/ponytail/SKILL.md` and review the change for correctness, safety, tests, and code that should not exist.
2. **pstack.** Follow the `interrogate` skill from the pstack plugin. It sends the change to several separate agents that try to break it, using steps from the `arena` skill in the folder next to it, so read that too. If several versions match, use the newest:
   - Claude Code: `~/.claude/plugins/cache/cursor-plugins/pstack/*/skills/interrogate/SKILL.md`
   - Cursor: `~/.cursor/plugins/cache/cursor-public/pstack/*/skills/interrogate/SKILL.md`
   - Codex: `~/.codex/plugins/cache/pstack-claude/pstack/*/skills/interrogate/SKILL.md`

   This pass ran only if at least two of those agents reported back. Start them even when the change is small. Trying to break the change yourself doesn't count. If the file isn't there, pstack isn't installed: continue with the other passes.
3. **Thermo-nuclear.** Follow `.agents/skills/thermo-nuclear-code-quality-review/SKILL.md`.

Keep the three passes separate until each one has finished. Wait for every agent you started before you write the report. A finding from one pass does not cancel a finding from another.

## Report

Start with one line that names the passes that ran and any that didn't, with the reason. For example: `Passes: ponytail and thermo-nuclear ran. pstack did NOT run: the plugin isn't installed.`

Then say what the change does, in two or three sentences.

Then list findings once, deduplicated. Keep a finding when any pass proved it or tied it to a concrete case. Mark which passes raised it. Put must-fix items first: bugs, security, data loss, and broken callers. Then should-fix items: missing tests, spaghetti, oversized files, and code that should not exist. Then smaller cleanups.

End with one verdict:

- `Fix these first:` and the must-fix numbers, if there are any.
- `Incomplete: <pass> didn't run`, if there are none but a pass is missing. Say how to get it running, such as `dev setup` for pstack. Never say `Ship` without all three passes.
- `Ship`, if all three ran and nothing must be fixed.
