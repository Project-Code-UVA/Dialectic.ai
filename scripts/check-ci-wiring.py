# /// script
# requires-python = ">=3.10"
# dependencies = ["pyyaml>=6"]
# ///
"""Check that "ci-passed" really means "all CI passed".

    uv run scripts/check-ci-wiring.py

Fails when:
  - a job in .github/workflows/ci.yml is not listed in ci-passed's `needs`
  - ci-passed is missing `if: always()` (a skipped required check counts as passing
    on GitHub, so without it a failed job would still let the PR merge)
  - another workflow runs on pull requests (PR checks must live in ci.yml so the
    gate covers them)
"""

import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
WORKFLOWS = ROOT / ".github" / "workflows"
CI = WORKFLOWS / "ci.yml"
GATE = "ci-passed"
PR_EVENTS = {"pull_request", "pull_request_target"}


def load(path):
    return yaml.safe_load(path.read_text(encoding="utf-8"))


def triggers(workflow):
    # PyYAML reads the bare key `on` as the boolean True.
    on = workflow.get("on", workflow.get(True))
    if isinstance(on, str):
        return {on}
    if isinstance(on, list):
        return set(on)
    return set(on or {})


def main():
    errors = []
    ci = load(CI)
    jobs = ci.get("jobs", {})

    gate = jobs.get(GATE)
    if gate is None:
        errors.append(f"ci.yml has no `{GATE}` job.")
    else:
        needs = gate.get("needs", [])
        needs = {needs} if isinstance(needs, str) else set(needs)
        missing = sorted(set(jobs) - {GATE} - needs)
        if missing:
            errors.append(f"Add these jobs to `{GATE}.needs` in ci.yml: {', '.join(missing)}")
        if "always()" not in str(gate.get("if", "")):
            errors.append(f"`{GATE}` must have `if: always()`.")

    for path in sorted(WORKFLOWS.glob("*.y*ml")):
        if path == CI:
            continue
        if triggers(load(path)) & PR_EVENTS:
            errors.append(f"{path.name} runs on pull requests. Move those jobs into ci.yml.")

    if errors:
        for e in errors:
            print(f"::error::{e}")
        sys.exit(1)
    print(f"CI wiring OK: {GATE} covers {len(jobs) - 1} jobs.")


if __name__ == "__main__":
    main()
