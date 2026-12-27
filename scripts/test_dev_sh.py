#!/usr/bin/env python3
"""Tests for dev.sh. Run from anywhere: python3 scripts/test_dev_sh.py

Each test copies the repo's files into a temporary clone with its own home folder and
puts fake versions of claude, codex, cursor-agent, gh, brew, npm and uv first on PATH.
The fakes remember what was "installed", "approved" and "signed in" as files under
~/state, so a whole setup can run without touching real accounts or the network.

Windows has no pseudo-terminal in Python, so the interactive tests are skipped there.
"""
import contextlib
import copy
import importlib.util
import io
import itertools
import json
import os
import re
import select
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.error
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WINDOWS = os.name == "nt"
BASH = os.environ.get("DEV_TEST_BASH") or (
    r"C:\Program Files\Git\bin\bash.exe" if WINDOWS else "/bin/bash"
)
SERVERS = ["playwright", "vercel", "supabase", "render"]
LOGINS = ["vercel", "supabase", "render"]
MAC = sys.platform == "darwin"
HAS_OPEN_DESIGN = MAC or WINDOWS  # there is no Linux version of the app
# The major version of Node.js the project uses.
NODE = json.loads((ROOT / "web/package.json").read_text(encoding="utf-8"))["engines"]["node"].split(".")[0]
CODEX_PSTACK = "1.0.2"
CLAUDE_PSTACK = "a" * 40  # the commit the team uses
# The tools in the tests' copy of the repo. They match the fakes below, not the real repo, so
# adding a tool to the project never breaks these tests. SharedToolTests reads the real files.
TOOLS = {
    ".ai/mcp.servers.json": {"servers": {
        "playwright": {"type": "stdio", "command": "npx", "args": ["-y", "@playwright/mcp@0.0.1"]},
        "vercel": {"type": "http", "url": "https://mcp.vercel.com"},
        "supabase": {"type": "http", "url": "https://mcp.supabase.com/mcp?project_ref=abc123&read_only=true"},
        "render": {"type": "http", "url": "https://mcp.render.com/mcp"},
    }},
    ".ai/codex-plugins.json": {
        "pstack@pstack-claude": {"repo": "michael-denyer/pstack-claude", "ref": f"v{CODEX_PSTACK}", "hook": True},
    },
    ".claude/settings.json": {
        "extraKnownMarketplaces": {"cursor-plugins": {"source": {
            "source": "github", "repo": "cursor/plugins", "ref": CLAUDE_PSTACK}}},
        "enabledPlugins": {"pstack@cursor-plugins": True},
    },
    ".cursor/settings.json": {"plugins": {"cursor-team-kit": {"enabled": True}, "pstack": {"enabled": True}}},
}

FAKES = {
    "claude": r"""
case "$*" in
  --version) echo "$(cat "$S/claude-version" 2>/dev/null || echo 9.9.9) (Claude Code)" ;;
  update) echo 9.9.10 >"$S/claude-version" ;;
  "plugin marketplace update cursor-plugins") ;;
  "plugin update pstack@cursor-plugins --scope user") echo 1.1.0 >"$S/claude-plugin" ;;
  "auth status") [ -f "$S/claude-account" ] ;;
  "auth login") touch "$S/claude-account" ;;
  "mcp get "*)
    if [ ! -f "$S/claude-trust" ]; then echo "  Status: ⏸ Pending approval (run claude here)"
    elif [ "$3" != playwright ] && [ ! -f "$S/claude-$3" ]; then echo "  Status: ! Needs authentication"
    else echo "  Status: ✔ Connected"; fi ;;
  "mcp login "*) [ -f "$S/claude-trust" ] && touch "$S/claude-$3" ;;
  "plugin list --json")
    if [ -f "$S/claude-plugin" ]; then echo "[{\"id\":\"pstack@cursor-plugins\",\"scope\":\"user\",\"enabled\":true,\"version\":\"$(cat "$S/claude-plugin")\"}]"; else echo "[]"; fi ;;
  "plugin marketplace add cursor/plugins@"*" --scope local")
    # Like the real one: refuses when the person's own settings name another version.
    [ ! -f "$S/claude-own-market" ] || exit 1
    echo "${4#*@}" >"$S/claude-market" ;;
  "plugin marketplace remove cursor-plugins --scope user") rm "$S/claude-own-market" ;;
  "plugin install "*) [ -f "$S/claude-market" ] && echo 1.0.0 >"$S/claude-plugin" ;;
  "mcp remove --scope "*" open-design") ;;
  "mcp add --scope user open-design -e ELECTRON_RUN_AS_NODE=1 -- "*)
    node -e '
      const [file, command, launcher] = process.argv.slice(1);
      const server = { command, args: [launcher], env: { ELECTRON_RUN_AS_NODE: "1" } };
      require("fs").writeFileSync(file, JSON.stringify({ mcpServers: { "open-design": server } }));
    ' "$HOME/.claude.json" "$9" "${10}" ;;
  "") touch "$S/claude-trust"; echo "fake claude opened" ;;
  *) echo "unexpected: claude $*" >&2; exit 64 ;;
esac
""",
    "codex": r"""
case "$*" in
  --version) echo "codex-cli 9.9.9" ;;
  "login status") [ -f "$S/codex-account" ] ;;
  login) touch "$S/codex-account" ;;
  "mcp list --json")
    [ -f "$S/codex-trust" ] || { echo "[]"; exit; }
    out='{"name":"playwright","enabled":true,"auth_status":"unsupported"}'
    for n in vercel supabase render; do
      a=not_logged_in; [ -f "$S/codex-$n" ] && a=o_auth
      out="$out,{\"name\":\"$n\",\"enabled\":true,\"auth_status\":\"$a\"}"
    done
    [ -f "$S/codex-open-design" ] && out="$out,$(cat "$S/codex-open-design")"
    echo "[$out]" ;;
  "mcp remove open-design") rm -f "$S/codex-open-design" ;;
  "mcp add open-design --env ELECTRON_RUN_AS_NODE=1 -- "*)
    node -e '
      const [command, launcher] = process.argv.slice(1);
      const transport = { type: "stdio", command, args: [launcher], env: { ELECTRON_RUN_AS_NODE: "1" } };
      console.log(JSON.stringify({ name: "open-design", enabled: true, transport, auth_status: "unsupported" }));
    ' "$7" "$8" >"$S/codex-open-design" ;;
  "mcp login "*) touch "$S/codex-$3" ;;
  # The real one can wait minutes for OpenAI's servers, so dev.sh must not call it.
  "plugin list"*) exit 64 ;;
  "plugin marketplace add michael-denyer/pstack-claude --ref v"*)
    # Like the real one: refuses a marketplace it already has at another version.
    [ ! -f "$S/codex-market" ] || [ "$(cat "$S/codex-market")" = "${6#v}" ] || exit 1
    echo "${6#v}" >"$S/codex-market" ;;
  "plugin marketplace remove pstack-claude") rm "$S/codex-market" ;;
  "plugin add pstack@pstack-claude")
    mkdir -p "$HOME/.codex/plugins/cache/pstack-claude/pstack/$(cat "$S/codex-market")"
    printf '\n[plugins."pstack@pstack-claude"]\nenabled = true\n' >>"$HOME/.codex/config.toml" ;;
  "plugin remove pstack-for-codex@other") sed -i.bak '/pstack-for-codex@other/,$d' "$HOME/.codex/config.toml" ;;
  "") touch "$S/codex-trust"; echo "fake codex opened"
    mkdir -p "$HOME/.codex"
    echo '[hooks.state."pstack@pstack-claude:hooks/codex-hooks.json:session_start:0:0"]' >>"$HOME/.codex/config.toml" ;;
  *) echo "unexpected: codex $*" >&2; exit 64 ;;
esac
""",
    "cursor-agent": r"""
case "$*" in
  --version) echo "2099.01.01" ;;
  status) if [ -f "$S/cursor-account" ]; then echo "✓ Logged in as someone"; else echo "Not logged in"; fi ;;
  login) touch "$S/cursor-account" ;;
  "mcp list")
    [ -f "$S/cursor-path" ] && echo "$PATH" >"$S/cursor-path"
    for n in playwright vercel supabase render; do
      if [ ! -f "$S/cursor-ok-$n" ]; then echo "$n: not loaded (needs approval)"
      elif [ "$n" != playwright ] && [ ! -f "$S/cursor-$n" ]; then echo "$n: requires_authentication"
      else echo "$n: ready"; fi
    done ;;
  "mcp enable "*) touch "$S/cursor-ok-$3" ;;
  "mcp login "*) touch "$S/cursor-$3" ;;
  "") echo "fake cursor opened"; mkdir -p "$HOME/.cursor/plugins/cache/cursor-public/"{pstack,cursor-team-kit}/abc ;;
  *) echo "unexpected: cursor-agent $*" >&2; exit 64 ;;
esac
""",
    "uv": r"""
case "$*" in
  --version) echo "uv $(cat "$S/uv-version" 2>/dev/null || echo 9.9.9)" ;;
  "self update --dry-run") ;;
  "self update") cp "$S/latest-uv" "$S/uv-version" ;;
  "sync --locked --check") [ -f .venv/ok ] ;;
  "sync --locked") mkdir -p .venv && touch .venv/ok ;;
  "run uvicorn"*) echo "fake api up"; [ -f "$S/api-crash" ] && exit 1; while :; do sleep 1; done ;;
  run*) if [ -f "$S/fail-pytest" ] && [ "$2" = pytest ]; then echo "1 failed: test_example"; exit 1; fi ;;
  *) echo "unexpected: uv $*" >&2; exit 64 ;;
esac
""",
    "npm": r"""
case "$*" in
  ci) mkdir -p node_modules && cp package-lock.json node_modules/.package-lock.json ;;
  "run dev"*) echo "fake web up"; while :; do sleep 1; done ;;
  run*|test) ;;
  *) echo "unexpected: npm $*" >&2; exit 64 ;;
esac
""",
    "gh": r"""
case "$*" in
  --version) echo "gh version 9.9.9 (2099-01-01)" ;;
  "auth status"*) [ -f "$S/gh" ] ;;
  "auth login"*) touch "$S/gh" ;;
  "auth setup-git"*) git remote set-url origin "$HOME/origin.git" ;;
esac
""",
    # Installing means copying the fake from the shelf into ~/.local/bin.
    "brew": r"""
case "$*" in
  "update --quiet") exit ;;
  "upgrade --cask claude-code") echo 9.9.10 >"$S/claude-version"; exit ;;
esac
for name in "$@"; do :; done
case "$name" in claude-code) name=claude ;; cursor-cli) name=cursor-agent ;; esac
[ -f "$HOME/broken-$name" ] && { echo "brew: could not download $name"; exit 1; }
mkdir -p "$HOME/.local/bin" && cp "$HOME/shelf/$name" "$HOME/.local/bin/$name"
""",
    # Every web page the tests may need. Nothing here reaches the network.
    "curl": r"""
for url in "$@"; do :; done
latest() { cat "$S/latest-$1" 2>/dev/null || echo "$2"; }
[ -f "$S/offline" ] && exit 6
case "$url" in
  https://nodejs.org/dist/latest-v"$NODE".x/SHASUMS256.txt) echo "abc123  node-v$(latest node "$NODE.99.0")-aix-ppc64.tar.gz" ;;
  https://pypi.org/pypi/uv/json) echo "{\"info\":{\"version\":\"$(latest uv 9.9.9)\"}}" ;;
  https://api.github.com/repos/cli/cli/releases/latest) echo "{\"tag_name\":\"v$(latest gh 9.9.9)\"}" ;;
  https://registry.npmjs.org/-/package/@anthropic-ai/claude-code/dist-tags) echo "{\"stable\":\"$(latest claude 9.9.8)\",\"latest\":\"99.0.0\"}" ;;
  https://registry.npmjs.org/-/package/@openai/codex/dist-tags) echo "{\"latest\":\"$(latest codex 9.9.9)\"}" ;;
  https://cursor.com/install) echo "DOWNLOAD_URL=https://downloads.cursor.com/lab/$(latest cursor 2099.01.01)-abc/x" ;;
  https://formulae.brew.sh/api/cask/claude-code.json) echo "{\"version\":\"$(latest claude 9.9.9)\"}" ;;
  https://raw.githubusercontent.com/cursor/plugins/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/harness/claude/.claude-plugin/plugin.json) echo "{\"version\":\"$(latest plugin 1.0.0)\"}" ;;
  *) echo "unexpected: curl $*" >&2; exit 22 ;;
esac
""",
    "open": """
[ "$*" = "-a Open Design" ] && [ ! -d "$HOME/Applications/Open Design.app" ] && exit 1
echo "$*" >>"$S/opened"
""",
    "xdg-open": 'echo "$*" >>"$S/opened"\n',
}

# The parts of the Open Design app that dev.sh touches.
FAKE_SIDECAR = """
import path from "node:path";
export const resolveSidecarClientEndpoint = (stamp) => path.join(import.meta.dirname, Object.values(stamp).join("-"));
"""
FAKE_DAEMON = """
import readline from "node:readline";
if (process.argv[2] !== "mcp" || !process.env.OD_DATA_DIR || !process.env.OD_MCP_DISCOVERY) process.exit(1);
for await (const line of readline.createInterface({ input: process.stdin })) {
  const { id } = JSON.parse(line);
  console.log(JSON.stringify({ jsonrpc: "2.0", id, result: { serverInfo: { name: "open-design" }, from: import.meta.filename } }));
}
"""


# The rest doesn't depend on the system, and Windows is slow at starting processes.
WINDOWS_TESTS = {
    "CommandTests.test_help",
    "CommandTests.test_check_passes_and_fails",
    "CommandTests.test_start_stops_both_when_one_crashes",
    "OpenDesignTests.test_agents_get_the_newest_version_after_an_update",
    "OpenDesignTests.test_setup_replaces_old_connections",
    "OpenDesignTests.test_status_does_not_open_the_app",
    "OpenDesignTests.test_status_finds_a_wrong_connection",
    "SharedToolTests.test_finds_added_tools",
    "SharedToolTests.test_finds_the_tools_in_this_repo",
    "SharedToolTests.test_names_the_keys_a_server_needs",
    "SharedToolTests.test_weekly_updater_keeps_licenses",
    "SharedToolTests.test_weekly_updater_moves_every_pinned_tool",
    "StatusTests.test_broken_skills_link",
    "StatusTests.test_no_push_access",
    "StatusTests.test_ready_machine",
    "StatusTests.test_works_from_a_subfolder",
    "UpdateTests.test_updates_only_what_is_old",
}


def slug(path):
    return re.sub(r"[^A-Za-z0-9]+", "-", str(path)).strip("-")


class DevShTest(unittest.TestCase):
    def setUp(self):
        # realpath: macOS temp folders sit behind a symlink, and dev.sh reports real paths.
        self.base = Path(os.path.realpath(tempfile.mkdtemp(prefix="dev-sh-")))
        self.addCleanup(shutil.rmtree, self.base, ignore_errors=True)
        self.home = self.base / "home dir"  # a space, as in many Windows user names
        self.repo = self.home / "code" / "dialectic"
        self.bin = self.base / "bin"
        self.state = self.home / "state"
        system = os.environ["PATH"] if WINDOWS else "/usr/bin:/bin:/usr/sbin:/sbin"
        self.env = {
            **{k: v for k, v in os.environ.items() if k in ("SYSTEMROOT", "TEMP", "TMP", "LANG", "PATHEXT")},
            "HOME": str(self.home),
            "PATH": str(self.bin) + os.pathsep + system,
            "SHELL": "/bin/zsh",
            "HOMEBREW_PREFIX": str(self.home / "homebrew"),
            "TERM": "xterm",
            "LC_ALL": "C.UTF-8" if not sys.platform == "darwin" else "en_US.UTF-8",
            "GIT_CONFIG_NOSYSTEM": "1",
        }
        if WINDOWS:
            self.env["LOCALAPPDATA"] = str(self.home / "AppData")
            self.env["USERPROFILE"] = str(self.home)

        # Every test starts from the same files, so they are made once and then copied.
        machine = os.environ.get("DEV_TEST_MACHINE")
        if machine:
            shutil.copytree(machine, self.base, symlinks=True, dirs_exist_ok=True)
            config = self.repo / ".git/config"  # the address of origin
            config.write_text(config.read_text().replace(Path(machine).as_posix(), self.base.as_posix()))
        else:
            self.new_machine()
        if WINDOWS:
            # Git Bash puts its own tools, such as curl, ahead of PATH. Every script reads this
            # file first, so the fakes win again.
            first = self.home / "fakes-first.sh"
            first.write_text(f"PATH=\"$(cygpath -u '{self.bin.as_posix()}'):$PATH\"\n", newline="\n")
            self.env["BASH_ENV"] = first.as_posix()

    def new_machine(self):
        for folder in (self.repo, self.bin, self.state, self.home / "shelf", self.home / "homebrew"):
            folder.mkdir(parents=True)
        files = subprocess.run(
            ["git", "ls-files", "-co", "--exclude-standard", "-z"],
            cwd=ROOT, capture_output=True, check=True,
        ).stdout.decode().split("\0")
        for name in filter(None, files):
            source, target = ROOT / name, self.repo / name
            if name == ".claude/skills" or not source.exists():
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
        self.write_tools(TOOLS)
        # On Windows this needs Developer Mode, as the repo itself does.
        (self.repo / ".claude/skills").symlink_to(
            os.path.join("..", ".agents", "skills"), target_is_directory=True)

        for name, body in FAKES.items():
            self.write_fake(self.home / "shelf" / name, body)
        self.have("curl")
        market = self.home / ".claude/plugins/marketplaces/cursor-plugins/.claude-plugin"
        market.mkdir(parents=True)
        (market / "marketplace.json").write_text(
            json.dumps({"plugins": [{"name": "pstack", "source": "./harness/claude"}]}))
        node = shutil.which("node")
        self.write_fake(self.bin / "node", f'case "$1" in -v | --version) echo v{NODE}.99.0; exit ;; esac\nexec "{Path(node).as_posix()}" "$@"\n')

        # Git's background cleanup would move files while a test compares them.
        (self.home / ".gitconfig").write_text(
            "[maintenance]\n\tauto = false\n[user]\n\tname = Test Person\n\temail = test@example.com\n")
        self.git("init", "-q", "--bare", str(self.home / "origin.git"))
        self.git("init", "-q", "-b", "main")
        self.git("remote", "add", "origin", (self.home / "origin.git").as_posix())
        self.git("add", "-A")
        self.git("commit", "-qm", "start")

    # -- building a machine ------------------------------------------------

    def write_fake(self, path, body):
        text = f'#!/usr/bin/env bash\nS="$HOME/state" NODE={NODE}\n' + body.lstrip("\n")
        path.write_text(text, encoding="utf-8", newline="\n")
        path.chmod(path.stat().st_mode | stat.S_IXUSR)

    def write_tools(self, tools):
        for name, content in tools.items():
            (self.repo / name).write_text(json.dumps(content, indent=2) + "\n", encoding="utf-8")

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.repo, env=self.env, check=True, capture_output=True)

    def have(self, *names):
        for name in names:
            shutil.copy2(self.home / "shelf" / name, self.bin / name)

    def mark(self, *names):
        for name in names:
            (self.state / name).touch()

    def fill_env(self, api_keys=True):
        for example, target in (("web/.env.example", "web/.env.local"), ("api/.env.example", "api/.env")):
            text = (self.repo / example).read_text()
            if not api_keys:
                (self.repo / target).write_text(re.sub(
                    r"^(DATABASE_URL|\w*SUPABASE\w*)=$", r"\1=secret-value", text, flags=re.M))
            else:
                (self.repo / target).write_text(re.sub(r"^(\w+)=$", r"\1=secret-value", text, flags=re.M))

    def ready_machine(self, *agents):
        """Everything installed, signed in and filled in."""
        self.have("npm", "uv", "gh", "brew", "open", *["cursor-agent" if a == "cursor" else a for a in agents])
        self.mark("gh", "claude-market")
        (self.state / "claude-plugin").write_text("1.0.0")
        if "codex" in agents:
            self.codex_plugin(CODEX_PSTACK)
        for agent in agents:
            self.mark(f"{agent}-account", f"{agent}-trust", *[f"{agent}-{s}" for s in LOGINS],
                      *[f"{agent}-ok-{s}" for s in SERVERS])
        (self.repo / "web/node_modules").mkdir(exist_ok=True)
        shutil.copy2(self.repo / "web/package-lock.json", self.repo / "web/node_modules/.package-lock.json")
        (self.repo / "api/.venv").mkdir(exist_ok=True)
        (self.repo / "api/.venv/ok").touch()
        self.fill_env()
        if "cursor" in agents:
            self.cursor_app()
            self.cursor_plugins()
        if HAS_OPEN_DESIGN:
            self.open_design()
            self.open_design_connections()

    def codex_plugin(self, version, hook=True, extra=False):
        """What Codex keeps on disk about its plugins."""
        (self.state / "codex-market").write_text(version + "\n")
        home = self.home / ".codex"
        shutil.rmtree(home, ignore_errors=True)
        (home / "plugins/cache/pstack-claude/pstack" / version).mkdir(parents=True)
        parts = ['[plugins."pstack@pstack-claude"]\nenabled = true', '  [plugins."pdf@openai"]\n  enabled = true',
                 '[plugins."pstack@off"]\nenabled = false']
        if hook:
            parts.append('[hooks.state."pstack@pstack-claude:hooks/x:0:0"]\ntrusted_hash = "x"')
        if extra:
            parts.append('[plugins."pstack-for-codex@other"]\nenabled = true')
        (home / "config.toml").write_text("\n\n".join(parts) + "\n")

    def latest(self, **versions):
        """What the internet says is the newest version of each tool."""
        for name, version in versions.items():
            (self.state / f"latest-{name}").write_text(version)

    def cursor_plugins(self):
        for name in ("pstack", "cursor-team-kit"):
            (self.home / ".cursor/plugins/cache/cursor-public" / name / "abc").mkdir(parents=True)

    def cursor_app(self, needs_login=()):
        mcps = self.home / ".cursor/projects" / slug(self.repo.as_posix()) / "mcps"
        for server in SERVERS:
            folder = mcps / f"project-0-{self.repo.name}-{server}"
            (folder / "tools").mkdir(parents=True, exist_ok=True)
            status = folder / "STATUS.md"
            if server in needs_login:
                status.write_text("The MCP server needs authentication.")
            elif status.exists():
                status.unlink()

    def open_design(self, version="1.0.0"):
        """Install the Open Design app and open it once."""
        if MAC:
            app = self.home / "Applications/Open Design.app"
            self.open_design_files(app / "Contents/Resources/app", version)
            self.open_design_program(app / "Contents/MacOS/Open Design")
        else:
            app = self.home / "AppData/Programs/Open Design/Open Design.exe"
            self.open_design_files(app.parent / "resources/app", version)
            self.open_design_program(app)
        self.open_design_space().mkdir(parents=True, exist_ok=True)
        (self.open_design_space() / "install.json").write_text(json.dumps({"launchPath": str(app)}))
        self.open_design_active(version)

    def open_design_space(self):
        data = "Library/Application Support" if MAC else "AppData/Roaming"
        name = "release-stable" if MAC else "release-stable-win"
        return self.home / data / "Open Design/launcher/channels/stable/namespaces" / name

    def open_design_active(self, version):
        (self.open_design_space() / "runtime.json").write_text(json.dumps({"active": {"version": version}}))

    def open_design_files(self, app, version):
        for name, text in (("package.json", json.dumps({"version": version})),
                           ("prebundled/daemon/daemon-cli.mjs", FAKE_DAEMON),
                           ("node_modules/@open-design/sidecar/dist/index.mjs", FAKE_SIDECAR)):
            (app / name).parent.mkdir(parents=True, exist_ok=True)
            (app / name).write_text(text)

    def open_design_program(self, path):
        """The app can run scripts as Node.js does, so Node.js stands in for it."""
        path.parent.mkdir(parents=True, exist_ok=True)
        node = Path(os.path.realpath(shutil.which("node")))
        if WINDOWS:
            shutil.copy2(node, path)
        else:
            self.write_fake(path, f'[ "$ELECTRON_RUN_AS_NODE" = 1 ] || exit 1\nexec "{node}" "$@"\n')

    def open_design_update(self, version):
        """What the app does when it updates itself: a new folder, and the old one goes."""
        shutil.rmtree(self.open_design_space() / "versions", ignore_errors=True)
        folder = self.open_design_space() / "versions" / version
        program = "payload/Open Design.app/Contents/MacOS/Open Design" if MAC else "payload/Open Design.exe"
        files = "payload/Open Design.app/Contents/Resources/app" if MAC else "payload/resources/app"
        self.open_design_files(folder / files, version)
        self.open_design_program(folder / program)
        (folder / "manifest.json").write_text(json.dumps({"entry": {"executable": program}}))
        self.open_design_active(version)

    def open_design_connections(self, command=None, args=None):
        """Connect every agent as setup does, or to the given program."""
        launcher = self.home / ".local/share/dialectic/open-design.mjs"
        launcher.parent.mkdir(parents=True, exist_ok=True)
        script = (ROOT / "dev.sh").read_text(encoding="utf-8")
        launcher.write_text(re.search(r"^open_design_launcher.*?<<'EOF'\n(.*?)^EOF$", script, re.M | re.S)[1],
                            encoding="utf-8", newline="\n")
        app = "Applications/Open Design.app/Contents/MacOS/Open Design" if MAC else "AppData/Programs/Open Design/Open Design.exe"
        server = {"command": command or str(self.home / app), "args": args or [str(launcher)],
                  "env": {"ELECTRON_RUN_AS_NODE": "1"}}
        servers = json.dumps({"mcpServers": {"mine": {"url": "https://example.com"}, "open-design": server}})
        (self.home / ".claude.json").write_text(servers)
        (self.home / ".cursor").mkdir(exist_ok=True)
        (self.home / ".cursor/mcp.json").write_text(servers)
        (self.state / "codex-open-design").write_text(json.dumps(
            {"name": "open-design", "enabled": True, "transport": {"type": "stdio", **server}}))

    # -- running dev.sh ----------------------------------------------------

    def dev(self, *args, cwd=None):
        done = subprocess.run(
            [BASH, str(self.repo / "dev.sh"), *args], cwd=cwd or self.repo, env=self.env,
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120,
        )
        return done.returncode, done.stdout.decode("utf-8", "replace")

    def talk(self, args, script, timeout=60, shell=None):
        """Run in a pseudo-terminal, answering each (pattern, keys) pair in order.

        With shell, start that shell instead, as a teammate's terminal does."""
        import pty

        pid, fd = pty.fork()
        if pid == 0:
            # Background jobs ignore Ctrl+C, and that would carry over to dev.sh.
            signal.signal(signal.SIGINT, signal.SIG_DFL)
            os.chdir(self.repo)
            command = shell or [BASH, "dev.sh", *args]
            os.execve(command[0], command, self.env)
        output, position, steps, deadline = "", 0, list(script), time.time() + timeout
        code = None
        try:
            while time.time() < deadline:
                if select.select([fd], [], [], 0.1)[0]:
                    try:
                        chunk = os.read(fd, 65536)
                    except OSError:
                        chunk = b""
                    if not chunk:
                        break
                    output += re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", chunk.decode("utf-8", "replace"))
                while steps:
                    found = re.search(steps[0][0], output[position:])
                    if not found:
                        break
                    position += found.end()
                    answer = steps.pop(0)[1]
                    if callable(answer):
                        answer = answer() or ""
                    if answer:
                        time.sleep(0.05)
                        os.write(fd, answer.encode())
            else:
                os.kill(pid, 9)
                self.fail(f"timed out waiting for {steps[:1]}\n{output[-3000:]}")
        finally:
            _, status = os.waitpid(pid, 0)
            code = os.waitstatus_to_exitcode(status)
            os.close(fd)
        self.assertFalse(steps, f"never asked {steps[:1]}\n{output[-3000:]}")
        return code, output

    def assertReady(self, code, output):
        self.assertEqual(code, 0, output)
        self.assertNotIn("✘", output.split("Final check")[-1])


class StatusTests(DevShTest):
    def test_ready_machine(self):
        self.ready_machine("claude", "codex", "cursor")
        code, out = self.dev("status", "--agent", "claude,codex,cursor")
        self.assertEqual(code, 0, out)
        self.assertIn("You're ready to build", out)
        self.assertNotIn("✘", out)

    def test_works_from_a_subfolder(self):
        self.ready_machine("codex")
        code, out = self.dev("status", "--agent", "codex", cwd=self.repo / "web" / "app")
        self.assertEqual(code, 0, out)

    def test_status_changes_nothing(self):
        self.have("npm", "uv", "claude", "codex", "cursor-agent", "gh")
        listing = lambda: sorted(
            (str(p), p.lstat().st_mtime_ns) for p in self.home.rglob("*") if p.is_file())
        before = listing()
        code, _ = self.dev("status")
        self.assertEqual(code, 1)
        self.assertEqual(before, listing())

    def test_names_blank_keys_without_values(self):
        self.ready_machine("codex")
        self.fill_env(api_keys=False)
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 0, out)  # AI keys are a warning, not a blocker
        self.assertIn("EXA_API_KEY", out)
        self.assertNotIn("secret-value", out)

    def test_blank_supabase_value_blocks(self):
        self.ready_machine("codex")
        env = self.repo / "api/.env"
        env.write_text(re.sub(r"^DATABASE_URL=.*$", 'DATABASE_URL=""', env.read_text(), flags=re.M))
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ api/\.env +blank: DATABASE_URL")

    def test_each_service_reported_separately(self):
        for agent in ("claude", "codex", "cursor"):
            with self.subTest(agent):
                self.ready_machine(agent)
                (self.state / f"{agent}-render").unlink()
                code, out = self.dev("status", "--agent", agent)
                self.assertEqual(code, 1, out)
                self.assertRegex(out, r"✘ Render server +needs sign-in")
                self.assertRegex(out, r"✔ Supabase server")

    def test_outdated_web_packages(self):
        self.ready_machine("codex")
        installed = self.repo / "web/node_modules/.package-lock.json"
        installed.write_text(re.sub(
            r'("node_modules/next": \{\s*"version": ")[^"]+', r"\g<1>0.0.1", installed.read_text()))
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ Web packages +out of date")

    def test_no_push_access(self):
        self.ready_machine("codex")
        self.git("remote", "set-url", "origin", str(self.home / "missing.git"))
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ GitHub access")

    def test_push_check_sends_nothing(self):
        self.ready_machine("codex")
        self.dev("status", "--agent", "codex")
        refs = subprocess.run(["git", "for-each-ref"], cwd=self.home / "origin.git",
                              env=self.env, capture_output=True, text=True).stdout
        self.assertEqual(refs, "")

    @unittest.skipIf(WINDOWS, "a Windows runner has its own Node on the registry PATH")
    def test_empty_machine(self):
        (self.bin / "node").unlink()
        self.have("brew")
        code, out = self.dev("status", "--agent", "claude")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ Node\.js +not installed")
        self.assertRegex(out, r"· Web packages +needs npm")
        self.assertNotIn("command not found", out)

    @unittest.skipIf(WINDOWS, "a Windows runner has its own Node on the registry PATH")
    def test_old_node(self):
        self.ready_machine("codex")
        self.write_fake(self.bin / "node", "echo v18.20.0\n")
        _, out = self.dev("status", "--agent", "codex")
        self.assertRegex(out, r"✘ Node\.js +v18\.20\.0 is too old")

    def test_missing_codex_plugin(self):
        self.ready_machine("codex")
        shutil.rmtree(self.home / ".codex")
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ Plugins +missing: pstack@pstack-claude")

    def test_codex_plugin_details(self):
        self.ready_machine("codex")
        self.codex_plugin(CODEX_PSTACK, hook=False)
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ Plugin hook +needs your approval")
        self.codex_plugin("0.0.1")
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ Plugins +missing: pstack@pstack-claude")
        self.codex_plugin(CODEX_PSTACK, extra=True)
        code, out = self.dev("status", "--agent", "codex")
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"! Plugins +installed, but you also have pstack-for-codex@other")

    def test_missing_cursor_plugin(self):
        self.ready_machine("cursor")
        shutil.rmtree(self.home / ".cursor/plugins/cache/cursor-public/pstack")
        code, out = self.dev("status", "--agent", "cursor")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"✘ Plugins +not downloaded yet: pstack\n")

    def test_broken_skills_link(self):
        self.ready_machine("claude")
        link = self.repo / ".claude/skills"
        if link.is_symlink():
            link.unlink()
        if not link.exists():
            link.write_text("../.agents/skills")  # what Windows checks out without symlinks
        _, out = self.dev("status", "--agent", "claude")
        self.assertRegex(out, r"✘ Shared skills")


class SharedToolTests(DevShTest):
    """Tools are added by editing these files. dev.sh has to pick them up by itself."""

    def assertFindsAll(self, tools):
        self.write_tools(tools)
        _, out = self.dev("status", "--agent", "claude,codex,cursor")
        for agent, heading in (("claude", "Claude Code"), ("codex", "Codex"), ("cursor", "Cursor")):
            section = re.search(rf"^{heading}\n((?:  .*\n)+)", out, re.M)[1].lower()
            for name, server in tools[".ai/mcp.servers.json"]["servers"].items():
                self.assertEqual(f"{name} server" in section, agent in server.get("targets", [agent]), out)
        plugins = [*tools[".ai/codex-plugins.json"], *tools[".claude/settings.json"]["enabledPlugins"],
                   *tools[".cursor/settings.json"]["plugins"]]
        for plugin in plugins:
            self.assertRegex(out, rf"✘ Plugins +(missing|not downloaded yet):.* {re.escape(plugin)}\b")
        return out

    def test_finds_the_tools_in_this_repo(self):
        self.have("npm", "uv", "claude", "codex", "cursor-agent", "gh")
        self.assertFindsAll({name: json.loads((ROOT / name).read_text(encoding="utf-8")) for name in TOOLS})

    def test_finds_added_tools(self):
        self.have("npm", "uv", "claude", "codex", "cursor-agent", "gh")
        tools = copy.deepcopy(TOOLS)
        tools[".ai/mcp.servers.json"]["servers"] |= {
            "acme": {"type": "http", "url": "https://mcp.example.com"},
            "acme-local": {"type": "stdio", "command": "npx", "args": [], "targets": ["claude", "cursor"]},
        }
        tools[".ai/codex-plugins.json"]["tidy@acme"] = {"repo": "acme/tidy", "ref": "v1.0.0"}
        tools[".claude/settings.json"]["enabledPlugins"]["formatter@acme"] = True
        tools[".cursor/settings.json"]["plugins"]["acme-kit"] = {"enabled": True}
        self.assertFindsAll(tools)

    def test_names_the_keys_a_server_needs(self):
        self.ready_machine("claude", "codex")
        tools = copy.deepcopy(TOOLS)
        tools[".ai/mcp.servers.json"]["servers"]["playwright"]["env_vars"] = ["ACME_KEY", "ACME_ID"]
        self.write_tools(tools)
        self.env["ACME_ID"] = "secret-value"
        code, out = self.dev("status", "--agent", "claude,codex")
        self.assertEqual(code, 1, out)
        self.assertEqual(len(re.findall(r"✘ Playwright server +needs the environment variable ACME_KEY\n", out)), 2, out)
        self.assertNotIn("secret-value", out)
        self.env["ACME_KEY"] = "secret-value"
        code, out = self.dev("status", "--agent", "claude,codex")
        self.assertEqual(code, 0, out)
        # Approving the server comes first.
        (self.state / "claude-trust").unlink()
        del self.env["ACME_KEY"]
        _, out = self.dev("status", "--agent", "claude")
        self.assertRegex(out, r"✘ Playwright server +needs your approval")

    def load_updater(self):
        spec = importlib.util.spec_from_file_location("bump", ROOT / "scripts/bump-shared-tools.py")
        bump = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(bump)
        bump.ROOT = self.repo
        return bump

    def test_every_outside_skill_has_its_license(self):
        licenses = ROOT / ".agents/licenses"
        ours = re.findall(r"^- `([\w-]+)`$", (licenses / "README.md").read_text(encoding="utf-8"), re.M)
        lock = json.loads((ROOT / "skills-lock.json").read_text(encoding="utf-8"))["skills"]
        missing = [
            path.parent.name for path in sorted((ROOT / ".agents/skills").glob("*/SKILL.md"))
            if not (licenses / f"{path.parent.name}.txt").exists()
            and (path.parent.name in lock or path.parent.name not in ours)
        ]
        self.assertEqual(missing, [], "These skills have no license. See .agents/licenses/README.md")

    def test_weekly_updater_keeps_licenses(self):
        bump = self.load_updater()
        pages = {
            "acme/one/c1/LICENSE": "One\r\n",
            "acme/one/c1/NOTICE.md": "Notice",
            "acme/many/c2/LICENSE": "Whole repo",
            "acme/many/c2/tidy/LICENSE.md": "Tidy only",
        }

        def page(url):
            path = url.removeprefix("https://raw.githubusercontent.com/")
            if path not in pages:
                raise urllib.error.HTTPError(url, 404, "Not Found", {}, io.BytesIO())
            return contextlib.nullcontext(io.BytesIO(pages[path].encode()))

        bump.open_url = page
        skills = {
            "one": {"source": "acme/one", "commit": "c1", "skillPath": "skills/one/SKILL.md"},
            "tidy": {"source": "acme/many", "commit": "c2", "skillPath": "tidy/skills/tidy/SKILL.md"},
            "none": {"source": "acme/none", "commit": "c3", "skillPath": "SKILL.md"},
        }
        self.write_tools({"skills-lock.json": {"skills": skills}})
        folder = self.repo / ".agents/licenses"
        shutil.rmtree(folder)
        folder.mkdir()
        (self.repo / ".agents/skills/ours").mkdir()
        for name in ("one", "tidy"):
            (self.repo / ".agents/skills" / name).mkdir()
        for name in ("ours", "gone", "tidy"):
            (folder / f"{name}.txt").write_text("Old", encoding="utf-8")

        out = "\n".join(bump.bump_licenses())
        for line in ("`gone`: removed", "`one`: added", "`tidy`: **changed", "`none`: **none found"):
            self.assertIn(line, out)
        self.assertEqual({file.name: file.read_bytes() for file in folder.iterdir()}, {
            "one.txt": b"One\n\nNotice\n", "ours.txt": b"Old", "tidy.txt": b"Tidy only\n"})
        self.assertEqual(len([*bump.bump_licenses()]), 1)  # only the missing one is left to say

    def test_weekly_updater_moves_every_pinned_tool(self):
        bump = self.load_updater()
        bump.npm_latest = {"@playwright/mcp": "0.0.1", "acme-mcp": "2.0.0"}.__getitem__
        bump.pypi_latest = {"acme-py": "3.1"}.__getitem__
        newest = {"michael-denyer/pstack-claude": "v1.0.3", "acme/tidy": f"v{CODEX_PSTACK}"}
        bump.open_url = lambda url: contextlib.nullcontext(
            type("Page", (), {"url": f"x/{newest[url.split('.com/')[1].removesuffix('/releases/latest')]}"}))
        tools = copy.deepcopy(TOOLS)
        servers = tools[".ai/mcp.servers.json"]["servers"]
        servers["acme"] = {"type": "stdio", "command": "npx", "args": ["-y", "acme-mcp@1.0.0"]}
        servers["acme-py"] = {"type": "stdio", "command": "uvx", "args": ["--from", "acme-py==3.0", "acme"]}
        servers["loose"] = {"type": "stdio", "command": "npx", "args": ["-y", "loose-mcp"]}
        # On the same version as another plugin, but already the newest.
        tools[".ai/codex-plugins.json"]["tidy@acme"] = {"repo": "acme/tidy", "ref": f"v{CODEX_PSTACK}"}
        self.write_tools(tools)

        self.assertEqual(len([*bump.bump_mcp_servers(), *bump.bump_codex_plugins()]), 3)
        text = {name: (self.repo / name).read_text(encoding="utf-8") for name in (*TOOLS, ".mcp.json")}
        for name in (".ai/mcp.servers.json", ".mcp.json"):
            for pin in ("@playwright/mcp@0.0.1", "acme-mcp@2.0.0", "acme-py==3.1", '"loose-mcp"'):
                self.assertIn(pin, text[name])
        plugins = json.loads(text[".ai/codex-plugins.json"])
        self.assertEqual([p["ref"] for p in plugins.values()], ["v1.0.3", f"v{CODEX_PSTACK}"])

        # Claude Code plugins are pinned to a commit, and move only when their own version does.
        versions = {"a": "1.0.0", "b": "1.0.0", "c": "1.1.0"}

        def page(url):
            commit, path = url.split("cursor/plugins/")[1].split("/", 1)
            found = {
                ".claude-plugin/marketplace.json": {"plugins": [{"name": "pstack", "source": "./harness/claude"}]},
                "harness/claude/.claude-plugin/plugin.json": {"version": versions[commit[0]]},
            }[path]
            return contextlib.nullcontext(io.StringIO(json.dumps(found)))

        bump.open_url = page
        for newest_commit, moved in (("b" * 40, 0), ("c" * 40, 1)):
            bump.head_commit = {"cursor/plugins": newest_commit}.__getitem__
            self.assertEqual(len([*bump.bump_claude_plugins()]), moved)
        settings = json.loads((self.repo / ".claude/settings.json").read_text(encoding="utf-8"))
        self.assertEqual(settings["extraKnownMarketplaces"]["cursor-plugins"]["source"]["ref"], "c" * 40)
        self.assertEqual(settings["enabledPlugins"], {"pstack@cursor-plugins": True})

        # Render's Python stays in the project's series. nvm skips versions that aren't releases.
        (self.repo / "api/.python-version").write_text("3.98\n")
        releases = [{"version": v, "stable": "-" not in v} for v in ("3.99.1", "3.98.8-rc.1", "3.98.7", "3.98.6")]
        for nvm, moved in (("v9.9.9", 2), ("v9.9.9", 0), ("nightly", 0)):
            bump.open_url = lambda url: contextlib.nullcontext(io.StringIO(json.dumps(releases)))
            bump.latest_release = {"nvm-sh/nvm": nvm}.__getitem__
            self.assertEqual(len([*bump.bump_python(), *bump.bump_nvm()]), moved)
        self.assertIn('value: "3.98.7"', (self.repo / "render.yaml").read_text(encoding="utf-8"))
        self.assertIn("\nNVM_VERSION=v9.9.9\n", (self.repo / "dev.sh").read_text(encoding="utf-8"))

        # Nothing pinned at all is fine too.
        self.write_tools({".ai/mcp.servers.json": {"servers": {}}})
        self.assertEqual([*bump.bump_mcp_servers()], [])


@unittest.skipUnless(HAS_OPEN_DESIGN, "Open Design has no Linux version")
class OpenDesignTests(DevShTest):
    AGENTS = ("claude", "codex", "cursor")

    def servers(self):
        """The Open Design entry each agent has now."""
        read = lambda path: json.loads((self.home / path).read_text())
        return {"claude": read(".claude.json")["mcpServers"]["open-design"],
                "codex": read("state/codex-open-design")["transport"],
                "cursor": read(".cursor/mcp.json")["mcpServers"]["open-design"]}

    def start(self, server):
        """Start a server as an agent would, and say which file answered."""
        hello = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize"}) + "\n"
        done = subprocess.run([server["command"], *server["args"]], env={**self.env, **server["env"]},
                              input=hello, capture_output=True, text=True, timeout=30)
        return json.loads(done.stdout)["result"]["from"]

    def test_agents_get_the_newest_version_after_an_update(self):
        self.ready_machine(*self.AGENTS)
        before = self.servers()
        self.assertNotIn("versions", self.start(before["claude"]))
        for version in ("2.0.0", "3.0.0"):
            self.open_design_update(version)
            for agent, server in self.servers().items():
                with self.subTest(agent=agent, version=version):
                    self.assertIn(version, self.start(server))
            code, out = self.dev("status", "--agent", ",".join(self.AGENTS))
            self.assertEqual(code, 0, out)
            self.assertRegex(out, rf"✔ Open Design app +ready, version {version}")
        self.assertEqual(self.servers(), before)
        # An update that is missing or half deleted: the installed app still works.
        shutil.rmtree(self.open_design_space() / "versions/3.0.0/payload")
        self.assertNotIn("versions", self.start(before["claude"]))

    def test_status_finds_a_wrong_connection(self):
        self.ready_machine(*self.AGENTS)
        status = lambda: self.dev("status", "--agent", ",".join(self.AGENTS))
        self.open_design_connections(command=str(self.home / "versions/0.9.0/Open Design"), args=["cli.mjs", "mcp"])
        code, out = status()
        self.assertEqual(code, 1)
        self.assertEqual(len(re.findall(r"✘ Open Design server +an old connection", out)), 3, out)

        for path in (".claude.json", ".cursor/mcp.json", "state/codex-open-design"):
            (self.home / path).unlink()
        _, out = status()
        self.assertEqual(len(re.findall(r"✘ Open Design server +not connected", out)), 3, out)

        self.open_design_connections()
        (self.home / ".local/share/dialectic/open-design.mjs").write_text("// an earlier launcher")
        _, out = status()
        self.assertEqual(len(re.findall(r"✘ Open Design server +an old connection", out)), 3, out)

        shutil.rmtree(self.open_design_space())
        _, out = status()
        self.assertRegex(out, r"✘ Open Design app +not installed, or never opened")
        self.assertEqual(len(re.findall(r"· Open Design server +after the Open Design app", out)), 3, out)

    def test_status_does_not_open_the_app(self):
        """Listing Cursor's servers starts them, and it gives them only a few variables."""
        self.ready_machine("cursor")
        (self.state / "cursor-path").touch()
        self.dev("status", "--agent", "cursor")
        server = self.servers()["cursor"]
        path = os.pathsep.join([self.env["PATH"], "/dialectic-dev-status"])
        done = subprocess.run([server["command"], *server["args"]], input="", capture_output=True, text=True,
                              env={**self.env, **server["env"], "PATH": path}, timeout=30)
        self.assertEqual((done.returncode, done.stdout), (1, ""))
        self.assertIn("dialectic-dev-status", (self.state / "cursor-path").read_text())

    def test_folder_only_connection_counts_as_old(self):
        self.ready_machine("claude")
        path = self.home / ".claude.json"
        config = json.loads(path.read_text())
        config["projects"] = {str(self.repo): {"mcpServers": {"open-design": {"command": "old"}}}}
        path.write_text(json.dumps(config))
        _, out = self.dev("status", "--agent", "claude")
        self.assertRegex(out, r"✘ Open Design server +an old connection")

    def test_setup_replaces_old_connections(self):
        self.ready_machine(*self.AGENTS)
        right = self.servers()
        self.open_design_connections(command="gone", args=["cli.mjs", "mcp"])
        code, out = self.dev("setup", "--agent", ",".join(self.AGENTS), "--yes")
        self.assertEqual(code, 0, out)
        self.assertIn("Open Design answered (version 1.0.0)", out)
        with ThreadPoolExecutor() as pool:
            reports = dict(zip(self.AGENTS, pool.map(
                lambda agent: self.dev("status", "--agent", agent)[1], self.AGENTS)))
        for agent, server in self.servers().items():
            with self.subTest(agent):
                self.assertIn("1.0.0", reports[agent])
                self.assertEqual(os.path.normcase(server["command"]), os.path.normcase(right[agent]["command"]))
                self.assertTrue(self.start(server))
        self.assertIn("mine", json.loads((self.home / ".cursor/mcp.json").read_text())["mcpServers"])

    def test_unreadable_cursor_file_is_left_alone(self):
        self.ready_machine("cursor")
        path = self.home / ".cursor/mcp.json"
        path.write_text('{ "mcpServers": { // my notes\n } }')
        code, out = self.dev("setup", "--agent", "cursor", "--yes")
        self.assertEqual(code, 1, out)
        self.assertIn("Cursor couldn't be connected", out)
        self.assertIn("// my notes", path.read_text())


class UpdateTests(DevShTest):
    def tracked_changes(self):
        return subprocess.run(["git", "status", "--porcelain"], cwd=self.repo, env=self.env,
                              capture_output=True, text=True).stdout

    def push_main(self, edit):
        """A teammate merges something into main."""
        self.git("push", "-q", "origin", "main")
        start = subprocess.run(["git", "rev-parse", "HEAD"], cwd=self.repo, env=self.env,
                               capture_output=True, text=True).stdout.strip()
        edit()
        self.git("commit", "-qam", "newer")
        self.git("push", "-q", "origin", "main")
        self.git("reset", "-q", "--hard", start)
        self.git("update-ref", "refs/remotes/origin/main", start)

    def test_everything_is_the_latest(self):
        self.ready_machine("claude", "codex", "cursor")
        self.git("push", "-q", "origin", "main")
        code, out = self.dev("update", "--agent", "claude,codex,cursor")
        self.assertEqual(code, 0, out)
        self.assertIn("You're on the latest versions. Nothing to update.", out)
        self.assertRegex(out, r"✔ Claude Code +9\.9\.9 is the latest")
        code, out = self.dev("status", "--agent", "claude,codex,cursor")
        self.assertEqual(code, 0, out)
        self.assertNotIn("Updates available", out)

    def test_updates_only_what_is_old(self):
        self.ready_machine("claude", "codex")
        self.git("push", "-q", "origin", "main")
        self.latest(uv="9.10.0", claude="9.9.10", plugin="1.1.0")
        self.codex_plugin("0.0.1")
        _, out = self.dev("status", "--agent", "claude,codex")
        self.assertRegex(out, r"Updates available\n  ! uv \(Python\) +9\.9\.9 to 9\.10\.0")
        code, out = self.dev("update", "--agent", "claude,codex")
        self.assertEqual(code, 1)
        self.assertIn("dev update --yes", out)
        self.assertNotIn("$ ", out)
        code, out = self.dev("update", "--agent", "claude,codex", "--yes")
        self.assertEqual(code, 0, out)
        self.assertEqual(re.findall(r"^  \$ (.*)", out, re.M), [
            "uv self update", "claude update",
            "claude plugin marketplace update cursor-plugins",
            "claude plugin update pstack@cursor-plugins --scope user",
            f"codex plugin marketplace add michael-denyer/pstack-claude --ref v{CODEX_PSTACK}",
            "codex plugin add pstack@pstack-claude"])
        self.assertIn("You're up to date.", out)
        self.assertEqual(self.tracked_changes(), "")

    def test_moves_claude_plugins_to_the_team_version(self):
        self.ready_machine("claude")
        self.git("push", "-q", "origin", "main")
        # Added by hand without a version, and already newer than the team's.
        self.mark("claude-own-market")
        (self.state / "claude-plugin").write_text("1.2.0")
        self.latest(plugin="1.1.0")
        code, out = self.dev("update", "--agent", "claude", "--yes")
        self.assertEqual(code, 0, out)
        self.assertIn("pstack 1.2.0 to 1.1.0", out)
        self.assertEqual((self.state / "claude-market").read_text().strip(), CLAUDE_PSTACK)
        self.assertEqual(self.tracked_changes(), "")

    def test_uses_homebrew_for_what_homebrew_installed(self):
        self.ready_machine("claude")
        self.git("push", "-q", "origin", "main")
        cask = self.home / "homebrew/Caskroom/claude-code/9.9.9"
        cask.mkdir(parents=True)
        (self.bin / "claude").rename(cask / "claude")
        (self.bin / "claude").symlink_to(cask / "claude")
        self.latest(claude="9.9.10")
        code, out = self.dev("update", "--agent", "claude", "--yes")
        self.assertEqual(code, 0, out)
        self.assertIn("$ brew upgrade --cask claude-code", out)
        self.assertNotIn("$ claude update", out)
        self.assertNotIn("Codex", out)

    def test_gets_main_and_its_packages(self):
        self.ready_machine("codex")
        lock = self.repo / "web/package-lock.json"
        self.push_main(lambda: lock.write_text(re.sub(
            r'("node_modules/react": \{\s*"version": )"[^"]+"', r'\1"99.0.0"', lock.read_text())))
        code, out = self.dev("update", "--agent", "codex", "--yes")
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"git pull --ff-only[\s\S]*npm ci[\s\S]*You're up to date")
        self.assertIn("99.0.0", lock.read_text())
        self.assertEqual(self.tracked_changes(), "")

    def test_never_moves_a_feature_branch(self):
        self.ready_machine("codex")
        self.push_main(lambda: (self.repo / "README.md").write_text("new"))
        self.git("switch", "-qc", "Me/feature")
        code, out = self.dev("update", "--agent", "codex", "--yes")
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"! Code +main is ahead of your branch")
        self.assertNotEqual((self.repo / "README.md").read_text(), "new")

    def test_unsaved_work_on_main_is_kept(self):
        self.ready_machine("codex")
        readme = self.repo / "README.md"
        self.push_main(lambda: readme.write_text("theirs"))
        readme.write_text("mine")
        code, out = self.dev("update", "--agent", "codex", "--yes")
        self.assertEqual(code, 1, out)
        self.assertIn("Your main couldn't be updated", out)
        self.assertEqual(readme.read_text(), "mine")

    def test_new_node_waits_for_a_new_terminal(self):
        self.ready_machine("codex")
        self.git("push", "-q", "origin", "main")
        versions = self.home / ".nvm/versions/node"
        for version in (f"v{NODE}.99.0", f"v{NODE}.100.0"):
            (versions / version / "bin").mkdir(parents=True)
            shutil.copy2(self.bin / "node", versions / version / "bin/node")
        (self.bin / "node").unlink()
        self.env["PATH"] = str(versions / f"v{NODE}.99.0/bin") + os.pathsep + self.env["PATH"]
        self.latest(node=f"{NODE}.100.0")
        code, out = self.dev("update", "--agent", "codex")
        self.assertEqual(code, 0, out)
        self.assertIn(f"{NODE}.100.0 is installed. Open a new terminal", out)

    def test_offline_is_not_the_latest(self):
        self.ready_machine("codex")
        self.git("push", "-q", "origin", "main")
        self.mark("offline")
        code, out = self.dev("update", "--agent", "codex")
        self.assertEqual(code, 1, out)
        self.assertIn("some checks didn't work", out)
        self.assertNotIn("You're on the latest", out)

    def test_leaves_a_switched_cursor_alone(self):
        self.ready_machine("cursor")
        self.git("push", "-q", "origin", "main")
        self.latest(cursor="2100.01.01")
        (self.home / ".cursor/grok-switch.json").write_text("{}")
        code, out = self.dev("update", "--agent", "cursor")
        self.assertEqual(code, 0, out)
        self.assertIn("switched it to Grok Build", out)


class CommandTests(DevShTest):
    def test_a_finished_command_never_waits_for_its_time_limit(self):
        """It used to, about once in 1,000 calls. The setup check then hung for a minute."""
        limit = re.search(r"^limit\(\) \{.*?^\}\n", (ROOT / "dev.sh").read_text(encoding="utf-8"), re.M | re.S)[0]
        calls = limit + """
            for i in $(seq 800); do
              start=$SECONDS; limit 25 true
              [ $((SECONDS - start)) -lt 20 ] || { echo "call $i hung"; exit 1; }
            done"""
        loops = [subprocess.Popen([BASH, "-c", calls], stdout=subprocess.PIPE, text=True) for _ in range(4)]
        self.assertEqual([loop.communicate()[0] for loop in loops], [""] * 4)

    def test_help(self):
        for args in ([], ["help"], ["--help"]):
            code, out = self.dev(*args)
            self.assertEqual(code, 0)
            for command in ("setup", "status", "login", "start", "check", "help"):
                self.assertIn(f"dev {command}", out)

    def test_mistakes(self):
        for args, message in (
            (["nope"], "Unknown command: nope"),
            (["status", "--nope"], "Unknown option: --nope"),
            (["status", "--agent", "vim"], "Unknown agent: vim"),
            (["status", "--agent"], "--agent needs a value"),
        ):
            code, out = self.dev(*args)
            self.assertEqual(code, 2, out)
            self.assertIn(message, out)

    def test_setup_without_a_terminal_needs_an_agent(self):
        code, out = self.dev("setup")
        self.assertEqual(code, 2)
        self.assertIn("--agent", out)

    def test_check_passes_and_fails(self):
        self.ready_machine("codex")
        code, out = self.dev("check")
        self.assertEqual(code, 0, out)
        self.assertIn("Everything passed", out)
        self.mark("fail-pytest")
        code, out = self.dev("check")
        self.assertEqual(code, 1, out)
        self.assertIn("api-tests failed", out)
        self.assertIn("1 failed: test_example", out)

    def test_start_stops_both_when_one_crashes(self):
        self.ready_machine("codex")
        self.mark("api-crash")
        code, out = self.dev("start")
        if "already using port" in out:
            self.skipTest("ports 3000 or 8000 are in use here")
        self.assertEqual(code, 1, out)
        self.assertIn("stopped by itself", out)

    def test_yes_installs_without_a_terminal(self):
        self.have("brew", "npm", "gh", "open")
        self.mark("gh")
        if WINDOWS:
            self.skipTest("Windows installs with winget")
        code, out = self.dev("setup", "--agent", "codex", "--yes")
        self.assertEqual(code, 1)  # sign-ins still need a person
        self.assertTrue((self.home / ".local/bin/codex").exists(), out)
        self.assertTrue((self.repo / "api/.venv/ok").exists(), out)
        self.assertIn("NEXT_PUBLIC_SUPABASE_URL=https://", (self.repo / "web/.env.local").read_text())
        self.assertIn("so I skipped them", out)
        self.assertEqual(self.committed_changes(), "")

    def committed_changes(self):
        return subprocess.run(["git", "status", "--short"], cwd=self.repo, env=self.env,
                              capture_output=True, text=True).stdout


@unittest.skipIf(WINDOWS, "needs a pseudo-terminal")
class SetupTests(DevShTest):
    ENTER = "\r"

    def paste_supabase_values(self):
        web, api = self.repo / "web/.env.local", self.repo / "api/.env"
        web.write_text(web.read_text().replace("PUBLISHABLE_KEY=", "PUBLISHABLE_KEY=sb_test"))
        api.write_text(api.read_text().replace("DATABASE_URL=", "DATABASE_URL=postgres://x"))
        return self.ENTER

    def get_open_design(self):
        if not HAS_OPEN_DESIGN:
            return []
        return [(r"open the download page", self.ENTER),
                (r"once you've done that", lambda: self.open_design() or self.ENTER),
                (r"Open Design answered", "")]

    def test_open_design_app_that_was_never_opened(self):
        if not HAS_OPEN_DESIGN:
            self.skipTest("Open Design has no Linux version")
        self.ready_machine("codex")
        shutil.rmtree(self.open_design_space())
        code, out = self.talk(["setup", "--agent", "codex"], [
            (r"Add a dev command", "n" + self.ENTER),
            (r"You have the app, so I opened it", ""),
            *self.get_open_design()[1:],
        ])
        self.assertReady(code, out)
        self.assertIn("-a Open Design", (self.state / "opened").read_text())

    def test_new_teammate_with_claude(self):
        """Nothing installed at all, down to Node, and nothing signed in."""
        (self.bin / "node").unlink()
        self.have("brew", "open", "xdg-open")
        self.git("remote", "set-url", "origin", str(self.home / "missing.git"))
        node = Path(shutil.which("node")).as_posix()
        nvm = self.home / ".nvm"
        nvm.mkdir()
        (nvm / "nvm.sh").write_text(
            f'nvm() {{ d="$HOME/.nvm/versions/node/v{NODE}.99.0/bin"; mkdir -p "$d"; '
            f"printf '#!/bin/sh\\nexec \"{node}\" \"$@\"\\n' >\"$d/node\"; "
            'cp "$HOME/shelf/npm" "$d/npm"; chmod +x "$d/node"; }\n')
        enter = self.ENTER
        code, out = self.talk(["setup"], [
            (r"Which coding agents", " " + enter),
            (r"Add a dev command", enter),
            (r"Go ahead\?", enter),
            (r"Press Enter to open the files", enter),
            (r"once you've saved", self.paste_supabase_values),
            (r"Press Enter to sign in to GitHub", enter),
            *self.get_open_design(),
            (r"sign in to your Claude Code account", enter),
            (r"Press Enter to open Claude Code", enter),
            (r"open the Vercel sign-in for Claude Code", enter),
            (r"open the Supabase sign-in for Claude Code", enter),
            (r"open the Render sign-in for Claude Code", enter),
            (r"Reloading your shell", "exit" + enter),
        ])
        self.assertReady(code, out)
        self.assertIn("supabase.com/dashboard/project/", (self.state / "opened").read_text())
        profile = (self.home / ".zshrc").read_text()
        self.assertIn(f'export PATH="{self.home}/.local/bin:$PATH"', profile)

        # A new terminal has that folder on its PATH. Updating the block must keep it.
        self.env["PATH"] += f":{self.home}/.local/bin"
        (self.repo / "api/.venv/ok").unlink()
        code, out = self.talk(["setup"], [(r"Go ahead\?", enter)])
        self.assertReady(code, out)
        self.assertEqual((self.home / ".zshrc").read_text(), profile)

        code, out = self.talk(["setup"], [])
        self.assertEqual(code, 0, out)
        self.assertIn("You're already set up", out)

    def test_codex_and_cursor_with_arrow_keys(self):
        self.ready_machine("codex", "cursor")
        for path in self.state.iterdir():
            if path.name.startswith(("codex-", "cursor-")):
                path.unlink()
        shutil.rmtree(self.home / ".codex")
        shutil.rmtree(self.home / ".cursor/plugins")
        down, enter = "\x1b[B", self.ENTER
        code, out = self.talk(["setup"], [
            (r"Which coding agents", down + " " + down + " " + enter),
            (r"Add a dev command", "n" + enter),
            (r"Codex plugins this repo uses[\s\S]*Go ahead\?", enter),
            (r"pstack@pstack-claude installed[\s\S]*sign in to your Codex account", enter),
            (r"Press Enter to open Codex", enter),
            *[(rf"open the {s.title()} sign-in for Codex", enter) for s in LOGINS],
            (r"sign in to your Cursor account", enter),
            (r"Approve them\?", enter),
            *[(rf"open the {s.title()} sign-in for Cursor", enter) for s in LOGINS],
            (r"open Cursor's terminal version", enter),
            (r"You're ready to build", ""),
        ])
        self.assertReady(code, out)
        self.assertNotIn("Claude Code\n", out.split("Checking what you already have")[1])
        self.assertFalse((self.home / ".zshrc").exists())

    def test_declining_everything_changes_nothing(self):
        self.have("brew", "npm")
        enter = self.ENTER
        code, out = self.talk(["setup", "--agent", "codex"], [
            (r"Add a dev command", "n" + enter),
            (r"Go ahead\?", "n" + enter),
            (r"Nothing was installed", ""),
            (r"Still to do", ""),
        ])
        self.assertEqual(code, 1, out)
        self.assertFalse((self.home / ".local").exists())
        self.assertFalse((self.repo / "web/node_modules").exists())
        self.assertFalse((self.repo / "api/.env").exists())

    def test_installer_that_fails_quietly(self):
        self.ready_machine("codex")
        (self.bin / "codex").unlink()
        (self.home / "shelf/codex").unlink()
        self.write_fake(self.bin / "brew", "exit 0\n")
        code, out = self.talk(["setup", "--agent", "codex"], [
            (r"Add a dev command", "n" + self.ENTER),
            (r"Go ahead\?", self.ENTER),
            (r"Codex can't be found after installing", ""),
        ])
        self.assertEqual(code, 1, out)

    def test_one_failed_install_does_not_stop_the_rest(self):
        self.have("brew", "npm", "gh", "open")
        self.mark("gh")
        self.fill_env()
        (self.home / "broken-codex").touch()
        code, out = self.talk(["setup", "--agent", "codex"], [
            (r"Add a dev command", "n" + self.ENTER),
            (r"Go ahead\?", self.ENTER),
            (r"Codex didn't install", ""),
            (r"API packages installed", ""),
            *([(r"open the download page", "s" + self.ENTER)] if HAS_OPEN_DESIGN else []),
            (r"Still to do", ""),
        ])
        self.assertEqual(code, 1, out)

    def test_backing_out_of_the_trust_prompt(self):
        self.ready_machine("claude")
        (self.state / "claude-trust").unlink()
        fake = self.bin / "claude"
        fake.write_text(fake.read_text().replace('"") touch "$S/claude-trust";', '"")'))
        code, out = self.talk(["login"], [
            (r"Press Enter to open Claude Code", self.ENTER),
            (r"aren't approved in Claude Code yet", ""),
        ])
        self.assertEqual(code, 1, out)
        self.assertNotIn("sign-in for Claude Code", out)

    def test_skipping_a_sign_in(self):
        self.ready_machine("claude")
        (self.state / "claude-render").unlink()
        code, out = self.talk(["login"], [(r"open the Render sign-in", "s" + self.ENTER)])
        self.assertEqual(code, 1, out)
        self.assertIn("Render", out.split("Still not connected")[1])

    def test_login_again_to_one_service(self):
        self.ready_machine("claude")
        code, out = self.talk(["login", "vercel"], [(r"open the Vercel sign-in", self.ENTER)])
        self.assertEqual(code, 0, out)
        code, out = self.talk(["login", "nope"], [])
        self.assertEqual(code, 2, out)

    def test_ctrl_c_during_setup(self):
        self.ready_machine("codex")
        (self.state / "codex-render").unlink()
        code, out = self.talk(["setup", "--agent", "codex"], [(r"Add a dev command", "\x03")])
        self.assertNotEqual(code, 0, out)
        self.assertIn("pick up where you left off", out)

    def test_start_and_ctrl_c(self):
        self.ready_machine("codex")
        code, out = self.talk(["start"], [(r"fake (api|web) up", ""), (r"fake (api|web) up", "\x03")])
        self.assertEqual(code, 0, out)
        left = subprocess.run(["pgrep", "-f", str(self.bin)], capture_output=True, text=True).stdout
        self.assertEqual(left, "", "servers were left running")

    def test_replaces_other_codex_pstacks(self):
        self.ready_machine("codex")
        self.codex_plugin("0.0.1", hook=False, extra=True)
        code, out = self.talk(["setup", "--agent", "codex"], [
            (r"Add a dev command", "n" + self.ENTER),
            (r"Codex plugins this repo uses[\s\S]*Go ahead\?", self.ENTER),
            (r"Remove pstack-for-codex@other\?", self.ENTER),
            (r"removed[\s\S]*Press Enter to open Codex", self.ENTER),
            (r"You're ready to build", ""),
        ])
        self.assertReady(code, out)
        self.assertTrue((self.home / ".codex/plugins/cache/pstack-claude/pstack" / CODEX_PSTACK).exists())
        self.assertNotIn("pstack-for-codex", (self.home / ".codex/config.toml").read_text())

    def test_yes_never_removes_a_plugin(self):
        self.ready_machine("codex")
        self.codex_plugin(CODEX_PSTACK, extra=True)
        code, out = self.dev("setup", "--agent", "codex", "--yes")
        self.assertEqual(code, 0, out)
        self.assertIn("pstack-for-codex", (self.home / ".codex/config.toml").read_text())

    def test_cursor_app_sign_in(self):
        self.ready_machine("cursor")
        if not Path("/Applications/Cursor.app").exists():
            self.skipTest("the Cursor app isn't installed here")
        self.cursor_app(needs_login=["render"])
        code, out = self.talk(["setup", "--agent", "cursor"], [
            (r"Add a dev command", "n" + self.ENTER),
            (r"open this project in the Cursor app", self.ENTER),
            (r"once every server shows", lambda: self.cursor_app() or self.ENTER),
            (r"You're ready to build", ""),
        ])
        self.assertReady(code, out)

    def test_repairs_a_broken_skills_link(self):
        self.ready_machine("codex")
        link = self.repo / ".claude/skills"
        link.unlink()
        link.write_text("../.agents/skills")
        code, out = self.talk(["setup", "--agent", "codex"], [
            (r"Add a dev command", "n" + self.ENTER), (r"Go ahead\?", self.ENTER)])
        self.assertEqual(code, 0, out)
        self.assertTrue(link.is_symlink())

    def test_never_deletes_a_real_skills_folder(self):
        self.ready_machine("codex")
        link = self.repo / ".claude/skills"
        link.unlink()
        link.mkdir()
        (link / "mine.md").write_text("keep me")
        code, out = self.talk(["setup", "--agent", "codex"], [
            (r"Add a dev command", "n" + self.ENTER), (r"Go ahead\?", self.ENTER)])
        self.assertEqual(code, 1, out)
        self.assertEqual((link / "mine.md").read_text(), "keep me")


@unittest.skipIf(WINDOWS, "zsh and bash profiles")
class ShellCommandTests(DevShTest):
    ADD = (r"Add a dev command", "\r")
    EXIT = (r"Reloading your shell", "exit\r")

    def add_command(self, *steps):
        return self.talk(["setup", "--agent", "codex"], [self.ADD, *steps, self.EXIT])

    def test_profile_keeps_everything_else(self):
        self.ready_machine("codex")
        profile = self.home / ".zshrc"
        profile.write_text("export MINE=1\n")
        self.add_command()
        once = profile.read_text()
        self.assertTrue(once.startswith("export MINE=1\n"))
        # An earlier version put a function in the block. It is replaced without asking.
        (self.home / ".local/bin/dev").unlink()
        profile.write_text(once.replace("case ", "function dev { old; }\ncase ", 1))
        code, out = self.talk(["setup", "--agent", "codex"], [self.EXIT])
        self.assertEqual(code, 0, out)
        self.assertEqual(profile.read_text(), once)

    def test_dev_works_in_the_terminal_that_ran_setup(self):
        self.ready_machine("codex")
        local = self.home / ".local/bin"
        path = self.env["PATH"]
        result = self.home / "result"
        for name, on_path in itertools.product(("zsh", "bash"), (True, False)):
            shell = shutil.which(name)
            if not shell:
                continue
            with self.subTest(shell=name, on_path=on_path):
                shutil.rmtree(local, ignore_errors=True)
                result.unlink(missing_ok=True)
                for profile in (".zshrc", ".bashrc", ".bash_profile"):
                    (self.home / profile).write_text("")
                self.env.update(SHELL=shell, PATH=path + (f":{local}" if on_path else ""))
                # Typing dev first makes the shell remember that there is no such command.
                start = f"cd web; dev; {BASH} ../dev.sh setup --agent codex\r"
                check = f"dev help >'{result}'; pwd >>'{result}'; exit\r"
                script = [(r"[%$#] ", start), self.ADD]
                script += [(r"already set up[\s\S]*[%$#] ", check + "exit\r")] if on_path else [
                    (r"Reloading your shell[\s\S]*[%$#] ", check), (r"exit[\s\S]*[%$#] ", "exit\r")]
                _, out = self.talk([], script, shell=[shell, "-i"])
                self.assertEqual("Reloading" in out, not on_path, out)
                self.assertIn("dev setup", result.read_text(), out)
                self.assertTrue(result.read_text().rstrip().endswith("/web"), "moved to another folder")

    def test_someone_elses_dev_is_left_alone(self):
        self.ready_machine("codex")
        self.write_fake(self.bin / "dev", "echo mine\n")
        code, out = self.talk(["setup", "--agent", "codex"], [self.ADD])
        self.assertEqual(code, 0, out)
        self.assertIn("already have a different dev command", out)
        self.assertFalse((self.home / ".local/bin/dev").exists())

    def test_new_terminals_find_homebrew_tools(self):
        """Someone who skipped the PATH step that Homebrew prints when it's installed."""
        self.ready_machine("codex")
        self.write_fake(self.bin / "uname", "echo Darwin\n")  # CI runs this on Linux.
        brew = self.home / "homebrew"
        for folder in ("bin", f"opt/node@{NODE}/bin"):
            (brew / folder).mkdir(parents=True)
        (self.bin / "brew").rename(brew / "bin/brew")
        (self.bin / "codex").rename(brew / "bin/codex")
        (self.bin / "node").rename(brew / f"opt/node@{NODE}/bin/node")
        # On Linux there is no stand-in Open Design app, so setup asks for it.
        steps = [] if HAS_OPEN_DESIGN else [(r"open the download page", "s\r")]
        code, out = self.add_command(*steps)
        self.assertEqual(code, 0, out)
        path = f'. "{self.home}/.zshrc"; command -v node; command -v codex'
        found = subprocess.run(["bash", "-c", path], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(found.stdout.splitlines(), [str(brew / f"opt/node@{NODE}/bin/node"), str(brew / "bin/codex")])

        # Homebrew sometimes links that Node itself. Then one folder is enough.
        (brew / f"opt/node@{NODE}/bin/node").rename(brew / "bin/node")
        (self.home / ".zshrc").unlink()
        self.add_command(*steps)
        self.assertNotIn(f"node@{NODE}", (self.home / ".zshrc").read_text())

    def test_command_runs_from_anywhere_in_the_repo(self):
        self.ready_machine("codex")
        self.add_command()
        for shell in ("zsh", "bash"):
            if not shutil.which(shell):
                continue
            def run(folder):
                return subprocess.run(
                    [shell, "-c", f'. "{self.home}/.zshrc"; dev help'], cwd=folder,
                    env=self.env, capture_output=True, text=True, timeout=30)
            self.assertIn("dev setup", run(self.repo / "web/app").stdout)
            outside = run(self.home)
            self.assertEqual(outside.returncode, 1)
            self.assertIn("inside the Dialectic.ai repo", outside.stderr)


def run_alone(test, machine):
    done = subprocess.run([sys.executable, __file__, test], capture_output=True, text=True,
                          encoding="utf-8", errors="replace", env={**os.environ, "DEV_TEST_MACHINE": machine})
    return test, done.returncode, done.stderr


def main(part="1/1"):
    """Runs every test, or with part "2/3" the second of three shares, one for each CI machine."""
    # Each test has its own folder and home, so they can all run side by side.
    names = [test.id().removeprefix("__main__.") for suite in
             unittest.defaultTestLoader.loadTestsFromModule(sys.modules["__main__"])
             for test in suite]
    if WINDOWS:
        names = [name for name in names if name in WINDOWS_TESTS]
    number, parts = map(int, part.split("/"))
    names = names[number - 1::parts]
    sys.stdout.reconfigure(encoding="utf-8")
    failed = 0
    first = DevShTest()
    first.setUp()
    try:
        with ThreadPoolExecutor(max_workers=os.cpu_count()) as pool:
            for name, code, log in pool.map(run_alone, names, itertools.repeat(str(first.base))):
                result = "FAILED" if code else "skipped" if "skipped=" in log else "ok"
                print(f"{result:8}{name}", flush=True)
                if code:
                    failed += 1
                    print(log)
    finally:
        first.doCleanups()
    print(f"{len(names)} tests, {failed} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    if len(sys.argv) > 1 and "/" not in sys.argv[1]:
        unittest.main()
    sys.exit(main(*sys.argv[1:]))
