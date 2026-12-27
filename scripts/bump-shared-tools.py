#!/usr/bin/env python3
"""Move the team to the newest versions of the tools Dependabot can't read.

    python scripts/bump-shared-tools.py
    python scripts/bump-shared-tools.py --licenses   # only .agents/licenses, for a new skill

Changes files and prints a summary; it commits nothing. The "Weekly tool updates" workflow
runs it and opens a PR. Covers the skills in skills-lock.json, the MCP servers pinned to a
version (npx or uvx), the Claude Code and Codex plugins, the Supabase CLI, Render's Python and
the nvm that dev.sh installs.
"""

import json
import re
import shutil
import subprocess
import sys
import urllib.error
import urllib.request
from functools import lru_cache
from pathlib import Path, PurePosixPath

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


def pypi_latest(package):
    with open_url(f"https://pypi.org/pypi/{package}/json") as page:
        return json.load(page)["info"]["version"]


def bump_skills():
    result = subprocess.run(
        [shutil.which("npx"), "-y", "skills", "update", "-p", "-y", "--json"],
        cwd=ROOT, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8",
    )
    if result.returncode:
        sys.exit(f"skills update failed:\n{result.stderr}")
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


@lru_cache
def first_file(repo, commit, folder, names):
    for name in names:
        try:
            with open_url(f"https://raw.githubusercontent.com/{repo}/{commit}/{folder / name}") as page:
                return page.read().decode("utf-8").replace("\r\n", "\n").strip() + "\n"
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise
    return ""


def find_license(skill):
    """The licence closest to the skill in its publisher's repo, with any notices."""
    for folder in PurePosixPath(skill["skillPath"]).parents:
        source = skill["source"], skill["commit"], folder
        if text := first_file(*source, ("LICENSE", "LICENSE.md", "LICENSE.txt")):
            notice = first_file(*source, ("NOTICE", "NOTICE.md", "NOTICE.txt"))
            return f"{text}\n{notice}" if notice else text
    return ""


def bump_licenses():
    """Skill licences require us to keep their text with our copy. A file added to a skill's
    own folder makes the skill look edited, and the next update deletes it, so they live in
    .agents/licenses/<skill>.txt."""
    folder = ROOT / ".agents/licenses"
    folder.mkdir(exist_ok=True)
    for file in sorted(folder.glob("*.txt")):
        if not (ROOT / ".agents/skills" / file.stem).exists():
            file.unlink()
            yield f"License of `{file.stem}`: removed with the skill"
    for name, skill in json.loads(read("skills-lock.json"))["skills"].items():
        file = folder / f"{name}.txt"
        old = file.read_text(encoding="utf-8") if file.exists() else ""
        new = find_license(skill)
        if not new:
            yield f"License of `{name}`: **none found in {skill['source']}, so check that we may use it**"
        elif new != old:
            write(f".agents/licenses/{name}.txt", new)
            yield f"License of `{name}`: {'**changed, so read it**' if old else 'added'}"


def bump_mcp_servers():
    registries = {
        "npx": (npm_latest, "https://www.npmjs.com/package/"),
        "uvx": (pypi_latest, "https://pypi.org/project/"),
    }
    for name, server in json.loads(read(".ai/mcp.servers.json"))["servers"].items():
        if server.get("command") not in registries:
            continue
        latest, page = registries[server["command"]]
        for arg in server.get("args", []):
            # <package>@1.2.3, or <package>==1.2.3 for Python
            pin = re.fullmatch(r"(@?[^@=\s]+)(@|==)(\d[\w.+-]*)", arg)
            if not pin:
                continue
            package, separator, old = pin.groups()
            new = latest(package)
            if new == old:
                continue
            path = ".ai/mcp.servers.json"
            write(path, read(path).replace(arg, f"{package}{separator}{new}"))
            subprocess.run([sys.executable, "scripts/sync-mcp.py"], cwd=ROOT, check=True,
                           stdout=subprocess.DEVNULL)
            yield f"MCP server `{name}`: [{package}]({page}{package}) {old} to {new}"


def head_commit(repo):
    return subprocess.run(
        ["git", "ls-remote", f"https://github.com/{repo}", "HEAD"],
        capture_output=True, text=True, check=True,
    ).stdout.split()[0]


def claude_plugin_version(repo, commit, name):
    def file(path):
        with open_url(f"https://raw.githubusercontent.com/{repo}/{commit}/{path}") as page:
            return json.load(page)

    plugins = file(".claude-plugin/marketplace.json")["plugins"]
    folder = next(plugin["source"] for plugin in plugins if plugin["name"] == name)
    return file(f"{folder.removeprefix('./')}/.claude-plugin/plugin.json")["version"]


def bump_claude_plugins():
    path = ".claude/settings.json"
    settings = json.loads(read(path))
    for plugin, enabled in settings.get("enabledPlugins", {}).items():
        name, market = plugin.split("@")
        source = settings.get("extraKnownMarketplaces", {}).get(market, {}).get("source", {})
        if not enabled or "ref" not in source:
            continue
        repo, old = source["repo"], source["ref"]
        new = head_commit(repo)
        # The repo also holds other plugins, so most of its commits don't change ours.
        versions = [claude_plugin_version(repo, commit, name) for commit in (old, new)]
        if versions[0] != versions[1]:
            source["ref"] = new
            write(path, json.dumps(settings, indent=2) + "\n")
            url = f"https://github.com/{repo}/compare/{old}...{new}"
            yield f"Claude Code plugin `{name}`: [{versions[0]} to {versions[1]}]({url})"


def latest_release(repo):
    # GitHub redirects this page to the newest stable release.
    with open_url(f"https://github.com/{repo}/releases/latest") as page:
        return page.url.rsplit("/", 1)[1]


def bump_codex_plugins():
    path = ".ai/codex-plugins.json"
    plugins = json.loads(read(path))
    for name, plugin in plugins.items():
        old, new = plugin["ref"], latest_release(plugin["repo"])
        if new != old and re.fullmatch(r"v[\d.]+", new):
            plugin["ref"] = new
            write(path, json.dumps(plugins, indent=2) + "\n")
            url = f"https://github.com/{plugin['repo']}/compare/{old}...{new}"
            yield f"Codex plugin `{name}`: [{old} to {new}]({url})"


def bump_supabase():
    path = "supabase/.cli-version"
    old, new = read(path).strip(), npm_latest("supabase")
    if new != old:
        write(path, new + "\n")
        url = f"https://github.com/supabase/cli/compare/v{old}...v{new}"
        yield f"Supabase CLI: [{old} to {new}]({url})"


def bump_python():
    """Render needs a full version. Everything else follows api/.python-version."""
    series = read("api/.python-version").strip()
    with open_url("https://raw.githubusercontent.com/actions/python-versions/main/versions-manifest.json") as page:
        releases = json.load(page)  # newest first
    new = next(r["version"] for r in releases if r["stable"] and r["version"].startswith(f"{series}."))
    text = read("render.yaml")
    before, old = re.search(r'(key: PYTHON_VERSION\n\s+value: )"([\d.]+)"', text).groups()
    if new != old:
        write("render.yaml", text.replace(f'{before}"{old}"', f'{before}"{new}"'))
        yield f"Python on Render: [{old} to {new}](https://docs.python.org/{series}/whatsnew/changelog.html)"


def bump_nvm():
    text = read("dev.sh")
    old, new = re.search(r"^NVM_VERSION=(\S+)$", text, re.M)[1], latest_release("nvm-sh/nvm")
    if new != old and re.fullmatch(r"v[\d.]+", new):
        write("dev.sh", text.replace(f"NVM_VERSION={old}", f"NVM_VERSION={new}"))
        yield f"nvm: [{old} to {new}](https://github.com/nvm-sh/nvm/compare/{old}...{new})"


def main():
    everything = (bump_skills, bump_licenses, bump_mcp_servers, bump_claude_plugins,
                  bump_codex_plugins, bump_supabase, bump_python, bump_nvm)
    for bump in (bump_licenses,) if "--licenses" in sys.argv[1:] else everything:
        for line in bump():
            print(f"- {line}")


if __name__ == "__main__":
    main()
