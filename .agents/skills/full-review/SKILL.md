---
name: full-review
description: Run one combined review of the current change with ponytail-review, pstack interrogate, and thermos. Use for a full review, full code review, team review, or a request to review with ponytail, pstack, and thermo-nuclear together.
---

# Full review

Review the change the user names. If they name nothing, review the current branch against `main`, including uncommitted changes. Do not edit code. Return one combined report.

## Passes

Run these three passes. Read each skill in full before you follow it.

1. **Lean and correctness.** Follow the `ponytail-review` skill.
2. **Adversarial proof.** Follow the pstack `interrogate` skill. That skill lives in the pstack plugin. If `interrogate` is not available, say so in the report and continue.
3. **Thermo-nuclear.** Follow the `thermos` skill. If the thermo-nuclear subagents are not available, follow `thermo-nuclear-review` and `thermo-nuclear-code-quality-review` yourself and then combine those two results the way `thermos` describes.

Keep the three passes separate until each one has finished. A finding from one pass does not cancel a finding from another.

## Report

Start with what the change does, in two or three sentences.

Then list findings once, deduplicated. Keep a finding when any pass proved it or tied it to a concrete case. Mark which passes raised it. Put must-fix items first: bugs, security, data loss, and broken callers. Then should-fix items: missing tests, spaghetti, oversized files, and code that should not exist. Then smaller cleanups.

End with one verdict: `Ship`, or `Fix these first:` and the must-fix numbers. Add one line for any pass that could not run, and what was not checked.
