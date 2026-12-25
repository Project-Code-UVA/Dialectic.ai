#!/usr/bin/env python3
"""Move the team to the newest versions of the tools Dependabot can't read.

    python scripts/bump-shared-tools.py

Changes files and prints a summary; it commits nothing. The "Weekly tool updates" workflow
runs it and opens a PR. Covers the skills in skills-lock.json, the Playwright MCP server,
the Codex plugins and the Supabase CLI.
"""

import json
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def write(path, text):
    (ROOT / path).write_text(text, encoding="utf-8", newline="\n")


def open_url(url):
    return urllib.request.urlopen(url, timeout=30)


def npm_latest(package):
    with open_url(f"https://registry.npmjs.org/{package}/latest") as page:
        return json.load(page)["version"]


def bump_skills():
    result = subprocess.run(
        [shutil.which("npx"), "-y", "skills", "update", "-p", "-y", "--json"],
        cwd=ROOT, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8",
    )
    if result.returncode:
        sys.exit(f"skills update failed:\n{result.stderr}")
    # The updater drops licence files, which those licences require us to keep. Putting one
    # back in its skill would make the skill look edited, so they go in their own folder.
    lost = subprocess.run(
        ["git", "ls-files", "--deleted", ".agents/skills/*/LICENSE*"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout.split()
    for path in lost:
        (ROOT / ".agents/licenses").mkdir(exist_ok=True)
        write(f".agents/licenses/{path.split('/')[2]}.txt", git_show(path))
    flagged = set(re.findall(r"audits on skills\.sh flag ([\w-]+)", result.stderr))
    before = json.loads(git_show("skills-lock.json"))["skills"]
    after = json.loads(read("skills-lock.json"))["skills"]
    for name, skill in after.items():
        old = before.get(name, {}).get("commit")
        if old and old != skill["commit"]:
            warning = " (**flagged by a skills.sh security audit**)" if name in flagged else ""
            url = f"https://github.com/{skill['source']}/compare/{old}...{skill['commit']}"
            yield f"Skill `{name}`: [changes]({url}){warning}"


def git_show(path):
    return subprocess.run(
        ["git", "show", f"HEAD:{path}"], cwd=ROOT, capture_output=True, text=True,
        encoding="utf-8", check=True,
    ).stdout


def bump_playwright():
    text = read(".ai/mcp.servers.json")
    old = re.search(r"@playwright/mcp@([\d.]+)", text)[1]
    new = npm_latest("@playwright/mcp")
    if new != old:
        for path in (".ai/mcp.servers.json", "docs/ai/README.md"):
            write(path, read(path).replace(f"@playwright/mcp@{old}", f"@playwright/mcp@{new}"))
        subprocess.run([sys.executable, "scripts/sync-mcp.py"], cwd=ROOT, check=True,
                       stdout=subprocess.DEVNULL)
        url = f"https://github.com/microsoft/playwright-mcp/compare/v{old}...v{new}"
        yield f"Playwright MCP server: [{old} to {new}]({url})"


def bump_codex_plugins():
    path = ".ai/codex-plugins.json"
    text = read(path)
    for name, plugin in json.loads(text).items():
        old = plugin["ref"]
        # GitHub redirects this page to the newest stable release.
        with open_url(f"https://github.com/{plugin['repo']}/releases/latest") as page:
            new = page.url.rsplit("/", 1)[1]
        if new != old and re.fullmatch(r"v[\d.]+", new):
            text = text.replace(f'"ref": "{old}"', f'"ref": "{new}"')
            write(path, text)
            url = f"https://github.com/{plugin['repo']}/compare/{old}...{new}"
            yield f"Codex plugin `{name}`: [{old} to {new}]({url})"


def bump_supabase():
    path = "supabase/.cli-version"
    old, new = read(path).strip(), npm_latest("supabase")
    if new != old:
        write(path, new + "\n")
        url = f"https://github.com/supabase/cli/compare/v{old}...v{new}"
        yield f"Supabase CLI: [{old} to {new}]({url})"


def main():
    for bump in (bump_skills, bump_playwright, bump_codex_plugins, bump_supabase):
        for line in bump():
            print(f"- {line}")


if __name__ == "__main__":
    main()
