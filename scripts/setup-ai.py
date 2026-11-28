#!/usr/bin/env python3
"""One-time (and safe to re-run) setup for the AI tooling in this repo.

    python scripts/setup-ai.py

It does three things:
  1. Creates the symlink  .claude/skills -> ../.agents/skills  (Claude Code only reads
     skills from .claude/skills, everything else reads .agents/skills directly).
  2. Adds the AI-tooling entries to .gitignore (skips lines already present).
  3. Adds the line-ending rules to .gitattributes (skips lines already present).

Then run `python scripts/sync-mcp.py` to generate the MCP configs.

On Windows, creating a symlink needs Developer Mode (or admin rights). If it fails the
script says what to do.
"""
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LINK = ROOT / ".claude" / "skills"
TARGET = "../.agents/skills"

GITIGNORE = [
    "CLAUDE.local.md",
    ".claude/settings.local.json",
]
GITATTRIBUTES = [
    "* text=auto",
    "*.sh text eol=lf",
    "*.cmd text eol=crlf",
    "*.bat text eol=crlf",
    ".mcp.json text eol=lf",
    ".cursor/mcp.json text eol=lf",
    ".codex/config.toml text eol=lf",
]


def ensure_lines(path, lines):
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    present = set(text.splitlines())
    missing = [line for line in lines if line not in present]
    if not missing:
        print(f"ok      {path.name} already has the AI tooling entries")
        return
    if text and not text.endswith("\n"):
        text += "\n"
    if text:
        text += "\n"
    text += "# AI tooling (scripts/setup-ai.py)\n" + "\n".join(missing) + "\n"
    path.write_text(text, encoding="utf-8", newline="\n")
    print(f"updated {path.name}: added {len(missing)} line(s)")


def ensure_link():
    if LINK.is_symlink():
        current = os.readlink(LINK).replace("\\", "/")
        if current.rstrip("/") == TARGET:
            print("ok      .claude/skills symlink is in place")
            return True
        print(f"problem .claude/skills points to '{current}', expected '{TARGET}'.")
        print("        Remove it and re-run this script.")
        return False
    if LINK.exists():
        print("problem .claude/skills exists but is not a symlink.")
        print("        On Windows this means git checked the link out as a plain file.")
        print("        Fix: turn on Developer Mode, run `git config --global core.symlinks true`,")
        print("        delete .claude/skills, then run `git checkout -- .claude/skills`")
        print("        (or just re-run this script after deleting it).")
        return False
    (ROOT / ".agents" / "skills").mkdir(parents=True, exist_ok=True)
    LINK.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.symlink(TARGET, LINK, target_is_directory=True)
    except OSError as e:
        print(f"problem could not create the symlink ({e}).")
        if os.name == "nt":
            print("        Turn on Developer Mode (Settings > System > For developers),")
            print("        then re-run this script.")
        return False
    print("created .claude/skills -> ../.agents/skills")
    return True


def main():
    ok = ensure_link()
    ensure_lines(ROOT / ".gitignore", GITIGNORE)
    ensure_lines(ROOT / ".gitattributes", GITATTRIBUTES)
    print()
    print("Next: python scripts/sync-mcp.py")
    if ok:
        print("Then commit everything, including .claude/skills (it's stored as a symlink).")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
