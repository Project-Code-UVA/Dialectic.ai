#!/usr/bin/env bash
#
# Developer setup for Dialectic.ai. Works on macOS, and on Windows through Git Bash.
#
#   ./dev.sh setup     first run; it offers to add a `dev` command
#   dev help           every command, from anywhere inside the repo
#
# Written for bash 3.2, the version macOS ships: no associative arrays, no ${x,,},
# no mapfile. The MCP servers and plugins it checks are read from the repo's own
# config files, so adding one there needs no change here.

NVM_VERSION=v0.42.0
ALL_AGENTS="claude codex cursor"
# Blank values that block setup. Any other blank value in .env.example is a warning.
REQUIRED_ENV=" NEXT_PUBLIC_SUPABASE_URL NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY NEXT_PUBLIC_API_URL DATABASE_URL SUPABASE_URL "
BLANK=$' \r"\''
BLOCK_BEGIN="# >>> dialectic dev command >>>"
BLOCK_END="# <<< dialectic dev command <<<"

START_DIR=$PWD
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
cd "$ROOT" || exit 1

# The Node.js version is in web/package.json, where CI and Vercel read it too.
IFS= read -r -d '' package <web/package.json
engine='"engines":[^}]*"node": *"([0-9]+)'
[[ $package =~ $engine ]] || { echo "web/package.json doesn't say which Node.js version to use." >&2 && exit 1; }
NODE_MAJOR=${BASH_REMATCH[1]}

case "$(uname -s)" in
  Darwin) OS=mac ;;
  MINGW* | MSYS* | CYGWIN*) OS=windows ;;
  *) OS=linux ;;
esac

TMP=$(mktemp -d "${TMPDIR:-/tmp}/dialectic-dev.XXXXXX") || exit 1
FINISHED=0
cleanup() {
  rm -rf "$TMP"
  [ -t 1 ] && printf '\033[?25h'
  [ "$FINISHED" = 1 ] || printf '\n\nStopped. Run %s %s to pick up where you left off.\n' "$(dev_name)" "${COMMAND:-setup}"
}
trap cleanup EXIT

AGENTS=""
ASSUME_YES=0
INTERACTIVE=0
[ -t 0 ] && [ -t 1 ] && INTERACTIVE=1

# ---------------------------------------------------------------- output

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  BOLD=$'\033[1m' DIM=$'\033[2m' RED=$'\033[31m' GREEN=$'\033[32m'
  YELLOW=$'\033[33m' CYAN=$'\033[36m' RESET=$'\033[0m'
else
  BOLD="" DIM="" RED="" GREEN="" YELLOW="" CYAN="" RESET=""
fi

say() { printf '%s\n' "$*"; }
title() { printf '\n%s%s%s\n' "$BOLD" "$*" "$RESET"; }
good() { printf '  %s✔%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '  %s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
bad() { printf '  %s✘%s %s\n' "$RED" "$RESET" "$*"; }
note() { printf '    %s%s%s\n' "$DIM" "$*" "$RESET"; }

# Show a command, then run it with its output visible.
run() {
  printf '  %s$ %s%s\n' "$DIM" "$*" "$RESET"
  "$@"
}

# ask "question": yes on Enter. Without a terminal, only --yes counts as a yes.
ask() {
  [ "$ASSUME_YES" = 1 ] && return 0
  [ "$INTERACTIVE" = 1 ] || return 1
  local reply
  printf '\n  %s%s%s [Y/n] ' "$BOLD" "$1" "$RESET"
  read -r reply || return 1
  case "$reply" in [nN]*) return 1 ;; *) return 0 ;; esac
}

# press_enter "to do something": Enter continues, s skips.
press_enter() {
  [ "$INTERACTIVE" = 1 ] || return 1
  local reply
  printf '\n  %sPress Enter %s%s %s(or type s to skip)%s ' "$BOLD" "$1" "$RESET" "$DIM" "$RESET"
  read -r reply || return 1
  case "$reply" in [sS]*) return 1 ;; *) return 0 ;; esac
}

# ---------------------------------------------------------------- helpers

has() { command -v "$1" >/dev/null 2>&1; }

# Run a command, stopping it after N seconds. macOS has no `timeout`.
limit() {
  local seconds=$1 pid watcher code
  shift
  "$@" </dev/null &
  pid=$!
  # Short naps, so nothing is left behind when this is stopped. A trap that ends one long nap
  # doesn't work: bash 3.2 sometimes runs it only after the nap. Windows can't delete a folder
  # that a process is in, hence cd.
  (
    cd /
    while [ "$seconds" -gt 0 ] && kill -0 "$pid"; do
      sleep 1
      seconds=$((seconds - 1))
    done
    kill "$pid"
  ) >/dev/null 2>&1 &
  watcher=$!
  wait "$pid" 2>/dev/null
  code=$?
  kill "$watcher" 2>/dev/null
  wait "$watcher" 2>/dev/null
  return "$code"
}

add_path() {
  [ -d "$1" ] || return 0
  case ":$PATH:" in *":$1:"*) ;; *) PATH="$1:$PATH" ;; esac
}

# Started from PowerShell 7, Windows PowerShell inherits a module path it can't use and
# loses basic commands such as Get-FileHash.
windows_powershell() { env -u PSModulePath powershell.exe "$@"; }

node_major() {
  local version
  version=$(node -v 2>/dev/null)
  case "$version" in v[0-9]*.*) version=${version#v} && echo "${version%%.*}" ;; esac
}

# The PATH that Windows gives new terminals. Git Bash shows the registry as files, and reading
# those is much faster than starting PowerShell, which is only needed if a %NAME% is unknown.
windows_registry_path() {
  local key value name all=""
  for key in HKEY_CURRENT_USER/Environment \
    "HKEY_LOCAL_MACHINE/SYSTEM/CurrentControlSet/Control/Session Manager/Environment"; do
    value=""
    IFS= read -r -d '' value <"/proc/registry/$key/Path"
    all="$all;$value"
  done
  while [[ $all =~ %([A-Za-z_][A-Za-z0-9_]*)% ]]; do
    name=${BASH_REMATCH[1]}
    # Git Bash spells some names in capitals. It also rewrites PATH, so that one is no use here.
    value=${!name:-}
    [ -n "$value" ] || { name=$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]') && value=${!name:-}; }
    case "$name=$value" in [Pp][Aa][Tt][Hh]=* | *= | *%*) break ;; esac
    all=${all//"${BASH_REMATCH[0]}"/$value}
  done
  case "$all" in
    ";" | *%*)
      windows_powershell -NoProfile -Command \
        "[Environment]::GetEnvironmentVariable('Path','User') + ';' + [Environment]::GetEnvironmentVariable('Path','Machine')" \
        </dev/null | tr -d '\r'
      ;;
    *) printf '%s\n' "$all" ;;
  esac
}

# Find tools that are installed but not on this shell's PATH yet, for example because
# the installer only changed the PATH of future terminals.
refresh_path() {
  if [ "$OS" = windows ]; then
    local registry
    registry=$(windows_registry_path 2>/dev/null)
    [ -n "$registry" ] && PATH="$PATH:$(cygpath -u -p "$registry" 2>/dev/null)"
    [ -n "${LOCALAPPDATA:-}" ] && add_path "$(cygpath -u "$LOCALAPPDATA")/cursor-agent"
  elif [ "$OS" = mac ]; then
    has brew || add_path "$BREW_HOME/bin"
    has brew || add_path /usr/local/bin
  fi
  add_path "$HOME/.local/bin"
  export PATH
  hash -r
  local major dir
  NODE_VERSION=$(node -v 2>/dev/null)
  major=${NODE_VERSION#v}
  major=${major%%.*}
  if [ "${major:-0}" -lt "$NODE_MAJOR" ]; then
    for dir in "${NVM_DIR:-$HOME/.nvm}/versions/node/v$NODE_MAJOR".*/bin \
      "$BREW_HOME/opt/node@$NODE_MAJOR/bin"; do
      [ -x "$dir/node" ] || continue
      export PATH="$dir:$PATH"
      hash -r
      NODE_VERSION=$(node -v 2>/dev/null)
      break
    done
  fi
}

open_url() {
  case "$OS" in
    mac) open "$1" ;;
    windows) rundll32.exe url.dll,FileProtocolHandler "$1" ;;
    *) xdg-open "$1" ;;
  esac >/dev/null 2>&1 || say "    Open this page: $1"
}

open_file() {
  case "$OS" in
    mac) open -t "$1" ;;
    windows) notepad.exe "$(cygpath -w "$1")" & ;;
    *) return 1 ;;
  esac >/dev/null 2>&1
}

# Sets NAME to what people call an agent or service. agent_name and service_name print it.
name_of() {
  case "$1" in
    claude) NAME="Claude Code" ;; codex) NAME=Codex ;; cursor) NAME=Cursor ;;
    supabase) NAME=Supabase ;; vercel) NAME=Vercel ;; render) NAME=Render ;;
    playwright) NAME=Playwright ;; *) NAME=$1 ;;
  esac
}
agent_name() { name_of "$1" && echo "$NAME"; }
service_name() { name_of "$1" && echo "$NAME"; }
agent_bin() {
  case "$1" in
    claude | codex) echo "$1" ;;
    # Windows installs a .cmd launcher, which Git Bash only finds by its full name.
    cursor) if has cursor-agent; then echo cursor-agent; else echo cursor-agent.cmd; fi ;;
  esac
}

# Reads the repo's config files, once per run of checks. Writes:
#   servers              "<agent> <type> <name>" for each MCP server this repo defines
#   server-keys          "<server> <names>" for servers that need variables you haven't set
#   cursor-plugin-names  the Cursor plugins this repo turns on
read_repo_config() {
  rm -f "$TMP"/servers "$TMP"/server-keys "$TMP"/cursor-plugin-names
  # shellcheck disable=SC2086
  has node && node -e '
    const fs = require("fs");
    const [folder, ...agents] = process.argv.slice(1);
    const read = (file) => JSON.parse(fs.readFileSync(file, "utf8"));
    const write = (name, lines) => fs.writeFileSync(`${folder}/${name}`, lines.map((line) => line + "\n").join(""));
    const servers = Object.entries(read(".ai/mcp.servers.json").servers);
    write("servers", agents.flatMap((agent) => servers
      .filter(([, s]) => (s.targets ?? [agent]).includes(agent))
      .map(([name, s]) => `${agent} ${s.type} ${name}`)));
    write("server-keys", servers
      .map(([name, s]) => [name, (s.env_vars ?? []).filter((key) => !process.env[key])])
      .filter(([, blank]) => blank.length)
      .map(([name, blank]) => `${name} ${blank.join(", ")}`));
    const { plugins = {} } = read(".cursor/settings.json");
    write("cursor-plugin-names", Object.keys(plugins).filter((name) => plugins[name].enabled));
  ' "$TMP" $ALL_AGENTS 2>/dev/null
}

# servers_for <agent> [http]: MCP servers this repo defines for the agent.
servers_for() {
  local agent type name
  [ -f "$TMP/servers" ] || read_repo_config
  [ -f "$TMP/servers" ] || return
  while read -r agent type name; do
    if [ "$agent" = "$1" ] && [ "${2:-$type}" = "$type" ]; then echo "$name"; fi
  done <"$TMP/servers"
}

supabase_ref() { sed -n 's/.*project_ref=\([a-z0-9]*\).*/\1/p' .ai/mcp.servers.json | head -1; }

saved_agents() { git config --local --get dialectic.dev-agents 2>/dev/null; }

has_agent() { case " $AGENTS " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

# ---------------------------------------------------------------- checks
#
# Each check only reads. It stores "state|detail" in $TMP/<id>:
#   ok    ready           warn  worth knowing, doesn't block
#   todo  needs fixing    wait  can't be checked until something else is fixed

put() { printf '%s|%s\n' "$2" "$3" >"$TMP/$1"; }
# load <check>: puts a result in STATE and DETAIL. This runs for every line dev prints, so it
# starts no other program: on Windows each one takes long enough to notice.
load() {
  STATE=todo DETAIL="could not be checked"
  [ -f "$TMP/$1" ] && IFS='|' read -r STATE DETAIL <"$TMP/$1"
  return 0
}
detail() { load "$1" && printf '%s\n' "$DETAIL"; }
is() { load "$1" && [ "$STATE" = "$2" ]; }
pending() { load "$1" && case "$STATE" in todo | wait) return 0 ;; *) return 1 ;; esac; }

check_git() {
  local key value name="" email=""
  while read -r key value; do
    case "$key" in user.name) name=$value ;; user.email) email=$value ;; esac
  done <<EOF
$(git config --get-regexp '^user\.(name|email)$')
EOF
  if [ -n "$name" ] && [ -n "$email" ]; then
    put git ok "commits as $name"
  else
    put git todo "your commit name or email isn't set"
  fi
}

# A dry-run push sends nothing, but GitHub still checks that you may push.
check_github() {
  local out
  if out=$(GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never limit 25 git push --dry-run --no-verify \
    origin "HEAD:refs/heads/dev-setup-access-check" 2>&1); then
    put github ok "you can push branches"
  else
    case "$out" in
      *"Could not resolve"* | *"unable to access"*"connect"*) put github warn "couldn't reach GitHub; are you online?" ;;
      *) put github todo "not signed in, or no push access" ;;
    esac
  fi
}

check_node() {
  local version=$NODE_VERSION major
  major=${version#v}
  major=${major%%.*}
  if [ -z "$major" ]; then
    put node todo "not installed"
  elif [ "$major" -lt "$NODE_MAJOR" ]; then
    put node todo "$version is too old; the project uses $NODE_MAJOR"
  elif [ "$major" -gt "$NODE_MAJOR" ]; then
    put node warn "$version; the project uses $NODE_MAJOR, so results may differ from CI"
  else
    put node ok "$version"
  fi
}

check_uv() {
  local version
  has uv || { put uv todo "not installed" && return; }
  # "uv 1.2.3 (details)"
  version=$(uv --version 2>/dev/null)
  version=${version#* }
  put uv ok "${version%% *}"
}

check_web_deps() {
  if ! has npm; then
    put web-deps wait "needs npm, which comes with Node.js"
  elif [ ! -f web/node_modules/.package-lock.json ]; then
    put web-deps todo "not installed"
  elif web_deps_match; then
    put web-deps ok "installed"
  else
    put web-deps todo "out of date; package-lock.json changed"
  fi
}

# npm records what it installed in node_modules/.package-lock.json. File dates can't be
# compared instead: git changes them on every branch switch.
web_deps_match() {
  node -e '
    const read = (f) => JSON.parse(require("fs").readFileSync(f, "utf8")).packages;
    const want = read("web/package-lock.json");
    const have = read("web/node_modules/.package-lock.json");
    const stale = Object.keys(want).some((name) =>
      name && (have[name] ? have[name].version !== want[name].version : !want[name].optional));
    process.exit(stale ? 1 : 0);
  ' 2>/dev/null
}

check_api_deps() {
  if ! has uv; then
    put api-deps wait "needs uv first"
  elif [ ! -d api/.venv ]; then
    put api-deps todo "not installed"
  elif (cd api && limit 60 uv sync --locked --check >/dev/null 2>&1); then
    put api-deps ok "installed"
  else
    put api-deps todo "out of date; uv.lock changed"
  fi
}

# blank_env <file>: given lines like NAME=, prints each NAME that has no value in the file.
blank_env() {
  local line key value filled=" "
  while IFS= read -r line || [ -n "$line" ]; do
    key=${line%%=*} value=${line#*=}
    [ "$key" = "$line" ] && continue
    # The last line for a name wins. Quotes and spaces alone are still blank.
    filled=${filled//" $key "/ }
    [ -n "${value//[$BLANK]/}" ] && filled="$filled$key "
  done <"$1"
  while IFS= read -r line || [ -n "$line" ]; do
    [[ $line =~ ^[A-Z][A-Z0-9_]*= ]] || continue
    key=${line%%=*}
    case "$filled" in *" $key "*) ;; *) echo "$key" ;; esac
  done
}

# check_env <id> <file> <example>: reports the names of blank variables, never values.
check_env() {
  local key required="" optional=""
  if [ ! -f "$2" ]; then
    put "$1" todo "file is missing"
    return
  fi
  for key in $(blank_env "$2" <"$3"); do
    case "$REQUIRED_ENV" in *" $key "*) required="$required $key" ;; *) optional="$optional $key" ;; esac
  done
  if [ -n "$required" ]; then
    put "$1" todo "blank:$required"
  elif [ -n "$optional" ]; then
    put "$1" warn "not needed yet, blank:$optional"
  else
    put "$1" ok "filled in"
  fi
}

check_skills() {
  local skill total=0
  for skill in .agents/skills/*/SKILL.md; do
    total=$((total + 1))
    if [ ! -f ".claude/skills/${skill#.agents/skills/}" ]; then
      put skills todo ".claude/skills isn't a working link, so Claude Code can't see them"
      return
    fi
  done
  put skills ok "$total skills"
}

first_line() { local line="" && IFS= read -r line; printf '%s\n' "${line%$'\r'}"; }

# Every agent check starts the same way: installed, then its version. The agents take a while
# to answer, so each check asks for everything at once and then waits.
check_agent_base() {
  local agent=$1 bin server
  bin=$(agent_bin "$agent")
  if ! has "$bin"; then
    put "$agent-cli" todo "not installed"
    put "$agent-account" wait "after it's installed"
    for server in $(servers_for "$agent"); do put "$agent-mcp-$server" wait "after it's installed"; done
    return 1
  fi
  put "$agent-cli" ok "$(limit 20 "$bin" --version 2>/dev/null | first_line)" &
}

check_claude() {
  local server
  put claude-plugins wait "after Claude Code is installed"
  check_agent_base claude || return
  if limit 30 claude auth status >/dev/null 2>&1; then
    put claude-account ok "signed in"
  else
    put claude-account todo "not signed in"
  fi &
  if ! has node; then
    put claude-plugins wait "after Node.js is installed"
    wait
    return
  fi
  for server in $(servers_for claude); do
    (
      out=$(limit 45 claude mcp get "$server" 2>&1)
      case "$out" in
        *Connected*) put "claude-mcp-$server" ok "connected" ;;
        *"Needs authentication"*) put "claude-mcp-$server" todo "needs sign-in" ;;
        *"ending approval"* | *ejected* | *isabled*) put "claude-mcp-$server" todo "needs your approval" ;;
        *"No MCP server"*) put "claude-mcp-$server" todo "not found" ;;
        *) put "claude-mcp-$server" todo "not connecting" ;;
      esac
    ) &
  done
  list_claude_plugins >"$TMP/claude-plugins.json"
  claude_missing_plugins "$TMP/claude-plugins.json" >"$TMP/claude-missing-plugins"
  if [ -s "$TMP/claude-missing-plugins" ]; then
    put claude-plugins todo "missing: $(tr '\n' ' ' <"$TMP/claude-missing-plugins")"
  else
    put claude-plugins ok "installed"
  fi
  wait
}

list_claude_plugins() { limit 30 claude plugin list --json 2>/dev/null; }

# Plugins the repo turns on in .claude/settings.json that this machine doesn't have.
# Takes the file that list_claude_plugins was saved to.
claude_missing_plugins() {
  node -e '
    const fs = require("fs");
    const path = require("path");
    const same = (a, b) => path.resolve(a).toLowerCase() === path.resolve(b).toLowerCase();
    let have = [];
    try { have = JSON.parse(fs.readFileSync(0, "utf8")); } catch {}
    const want = JSON.parse(fs.readFileSync(".claude/settings.json", "utf8")).enabledPlugins ?? {};
    for (const id of Object.keys(want).filter((id) => want[id])) {
      const found = have.some((p) =>
        p.id === id && p.enabled && (!p.projectPath || same(p.projectPath, process.cwd())));
      if (!found) console.log(id);
    }
  ' <"$1"
}

check_codex() {
  local server name status kind plugin missing="" extra="" hook=""
  put codex-plugins wait "after Codex is installed"
  put codex-plugins-hook wait "after the plugins are installed"
  check_agent_base codex || return
  if limit 30 codex login status >/dev/null 2>&1; then
    put codex-account ok "signed in"
  else
    put codex-account todo "not signed in"
  fi &
  if ! has node; then
    put codex-plugins wait "after Node.js is installed"
    wait
    return
  fi
  codex_plugins >"$TMP/codex-plugin-findings" &
  limit 45 codex mcp list --json >"$TMP/codex.json" 2>/dev/null
  wait
  while read -r kind plugin; do
    case "$kind" in missing) missing="$missing$plugin " ;; extra) extra="$extra$plugin " ;; hook) hook=1 ;; esac
  done <"$TMP/codex-plugin-findings"
  if [ -n "$missing" ]; then
    put codex-plugins todo "missing: $missing"
  elif [ -n "$extra" ]; then
    put codex-plugins warn "installed, but you also have $extra"
  else
    put codex-plugins ok "installed"
  fi
  if [ -n "$hook" ]; then
    put codex-plugins-hook todo "needs your approval"
  elif [ -z "$missing" ]; then
    put codex-plugins-hook ok "approved"
  fi
  node -e '
    let list = [];
    try { list = JSON.parse(require("fs").readFileSync(0, "utf8")); } catch {}
    for (const s of list) console.log(s.name + " " + (s.enabled ? s.auth_status : "disabled"));
  ' <"$TMP/codex.json" >"$TMP/codex-servers"
  for server in $(servers_for codex); do put "codex-mcp-$server" todo "Codex doesn't trust this folder yet"; done
  while read -r name status; do
    [ -f "$TMP/codex-mcp-$name" ] || continue
    case "$status" in
      not_logged_in) put "codex-mcp-$name" todo "needs sign-in" ;;
      disabled) put "codex-mcp-$name" todo "turned off in your Codex settings" ;;
      unsupported) put "codex-mcp-$name" ok "ready" ;;
      unknown) put "codex-mcp-$name" warn "Codex couldn't tell whether you're signed in" ;;
      *) put "codex-mcp-$name" ok "signed in" ;;
    esac
  done <"$TMP/codex-servers"
}

# Compares this machine with .ai/codex-plugins.json. Prints one line per finding:
#   missing <plugin>   not installed, or not the version the team uses
#   extra <plugin>     another edition of a plugin the team uses, so its skills show up twice
#   hook <plugin>      installed, but its hook isn't approved yet
# Reads Codex's own files, because "codex plugin list" waits for OpenAI's servers and can
# take minutes.
codex_plugins() {
  node -e '
    const fs = require("fs");
    const path = require("path");
    const home = process.env.CODEX_HOME || path.join(require("os").homedir(), ".codex");
    let config = "";
    try { config = fs.readFileSync(path.join(home, "config.toml"), "utf8"); } catch {}
    // Each part starts at a [table] line.
    const have = config.split(/^(?=[ \t]*\[)/m)
      .filter((part) => !/^[ \t]*enabled\s*=\s*false/m.test(part))
      .map((part) => part.match(/^[ \t]*\[plugins\."([^"]+)"\]/)?.[1])
      .filter(Boolean);
    const want = JSON.parse(fs.readFileSync(".ai/codex-plugins.json", "utf8"));
    for (const [id, { ref, hook }] of Object.entries(want)) {
      const [name, market] = id.split("@");
      const files = path.join(home, "plugins/cache", market, name, ref.replace(/^v/, ""));
      if (!have.includes(id) || !fs.existsSync(files)) console.log("missing " + id);
      else if (hook && !config.includes(`[hooks.state."${id}:`)) console.log("hook " + id);
      for (const other of have) if (other !== id && other.startsWith(name)) console.log("extra " + other);
    }
  '
}

codex_plugins_that() { sed -n "s/^$1 //p" "$TMP/codex-plugin-findings"; }

cursor_app_installed() {
  case "$OS" in
    mac) [ -d /Applications/Cursor.app ] || [ -d "$HOME/Applications/Cursor.app" ] ;;
    windows) [ -n "${LOCALAPPDATA:-}" ] && [ -d "$(cygpath -u "$LOCALAPPDATA")/Programs/cursor" ] ;;
    *) has cursor ;;
  esac
}

# The editor and the terminal version keep separate approvals and sign-ins. The editor
# records each server under ~/.cursor/projects/<repo path with dashes>/mcps/.
cursor_editor_dir() {
  local slug dir LC_ALL=C
  slug=$ROOT
  [ "$OS" = windows ] && slug=$(cygpath -m "$ROOT")
  slug=${slug//[!A-Za-z0-9]/-}
  while [[ $slug == *--* ]]; do slug=${slug//--/-}; done
  slug=${slug#-}
  slug=${slug%-}
  shopt -s nocasematch
  for dir in "$HOME/.cursor/projects"/*/; do
    dir=${dir%/}
    [[ ${dir##*/} == "$slug" ]] && echo "$dir/mcps" && return
  done
}

check_cursor() {
  local bin server line editor folders plugin missing=""
  bin=$(agent_bin cursor)
  # The app and the terminal version share one plugin folder.
  if ! has node; then
    put cursor-plugins wait "after Node.js is installed"
  else
    while read -r plugin; do
      folders=("$HOME/.cursor/plugins/cache"/*/"$plugin"/*/)
      [ -d "${folders[0]}" ] || missing="$missing $plugin"
    done <"$TMP/cursor-plugin-names"
    if [ -n "$missing" ]; then
      put cursor-plugins todo "not downloaded yet:$missing"
    else
      put cursor-plugins ok "installed"
    fi
  fi
  if check_agent_base cursor; then
    case "$(limit 30 "$bin" status 2>&1)" in
      *"Not logged in"*) put cursor-account todo "not signed in" ;;
      *"ogged in"*) put cursor-account ok "signed in" ;;
      *) put cursor-account todo "couldn't tell whether you're signed in" ;;
    esac &
    if has node; then
      for server in $(servers_for cursor); do put "cursor-mcp-$server" todo "not connecting"; done
      # This starts every server. PATH is the only variable of ours that Cursor passes on, so
      # the marker in it tells the Open Design launcher not to open the app.
      PATH="$PATH:/dialectic-dev-status" limit 60 "$bin" mcp list >"$TMP/cursor-servers" 2>/dev/null
      while IFS=: read -r server line; do
        [ -f "$TMP/cursor-mcp-$server" ] || continue
        case "${line# }" in
          ready*) put "cursor-mcp-$server" ok "ready" ;;
          *approval*) put "cursor-mcp-$server" todo "needs your approval" ;;
          *authentication*) put "cursor-mcp-$server" todo "needs sign-in" ;;
          disabled*) put "cursor-mcp-$server" todo "turned off; needs your approval" ;;
        esac
      done <"$TMP/cursor-servers"
    fi
  fi
  if ! cursor_app_installed; then
    put cursor-editor ok "app not installed, nothing to do"
    wait
    return
  fi
  missing=""
  editor=$(cursor_editor_dir)
  for server in $(servers_for cursor); do
    folders=("$editor"/project-*-"$server")
    if [ -z "$editor" ] || [ ! -d "${folders[0]}" ] || [ -f "${folders[0]}/STATUS.md" ]; then
      missing="$missing $(service_name "$server")"
    fi
  done
  if [ -n "$missing" ]; then
    put cursor-editor todo "not connected in the app:$missing"
  else
    put cursor-editor ok "servers connected in the app"
  fi
  wait
}

# ---------------------------------------------------------------- Open Design
#
# The team's designs live in the Open Design desktop app, which has an MCP server. Its files
# move with every update, so agents are given the launcher below instead of a path into the
# app. It can't be a shared server in .ai/mcp.servers.json: the paths differ per computer.
# There is no Linux version of the app, so all of this is skipped there.

open_design_launcher() {
  cat <<'EOF'
// dialectic open design: written by dev.sh, so change it there.
//
// Starts Open Design's MCP server for a coding agent. Each update puts the app in a new
// folder, so this looks up the newest one every time instead of remembering a path.
//   --check          say which version an agent would get, and test it if the app is open
//   --check --start  test it even if that means starting the app in the background
//   --runner         print the program that agents use to run this file
import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";

const mac = process.platform === "darwin";
const checking = process.argv.includes("--check");
const fail = (message) => {
  (checking ? console.log : console.error)(message);
  process.exit(1);
};
const read = (...parts) => {
  try {
    return JSON.parse(fs.readFileSync(path.join(...parts), "utf8"));
  } catch {
    return null;
  }
};

const data = mac
  ? path.join(os.homedir(), "Library/Application Support/Open Design")
  : path.join(process.env.APPDATA ?? path.join(os.homedir(), "AppData/Roaming"), "Open Design");
const spaces = path.join(data, "launcher/channels/stable/namespaces");
const [space] = (fs.existsSync(spaces) ? fs.readdirSync(spaces) : [])
  .map((name) => ({ name, dir: path.join(spaces, name), install: read(spaces, name, "install.json") }))
  .filter((s) => s.install)
  .sort((a, b) => (b.install.updatedAt ?? "").localeCompare(a.install.updatedAt ?? ""));
if (!space) fail("not installed, or never opened");

// The active update, then the one before it, then the app as it was first installed.
const installed = space.install.launchPath;
const { active, lastSuccessful } = read(space.dir, "runtime.json") ?? {};
const programs = [active, lastSuccessful].filter(Boolean).map(({ version }) => {
  const dir = path.join(space.dir, "versions", version);
  const program = read(dir, "manifest.json")?.entry?.executable;
  return program && path.join(dir, program);
});
programs.push(mac ? path.join(installed, "Contents/MacOS", path.basename(installed, ".app")) : installed);

const parts = (program) => {
  const contents = path.resolve(path.dirname(program), mac ? ".." : ".");
  const app = path.join(contents, mac ? "Resources/app" : "resources/app");
  const name = `${path.basename(program)} Helper`;
  const helper = path.join(contents, `Frameworks/${name}.app/Contents/MacOS/${name}`);
  return {
    run: mac && fs.existsSync(helper) ? helper : program,
    cli: path.join(app, "prebundled/daemon/daemon-cli.mjs"),
    sidecar: path.join(app, "node_modules/@open-design/sidecar/dist/index.mjs"),
    version: read(app, "package.json")?.version,
  };
};
const found = programs.filter(Boolean).map(parts)
  .find(({ run, cli, sidecar }) => [run, cli, sidecar].every((file) => fs.existsSync(file)));
if (!found) fail("missing or incomplete; install the app again");
if (process.argv.includes("--runner")) {
  // The installed app stays in one place, unlike its updates.
  const { run } = parts(programs.at(-1));
  if (!fs.existsSync(run)) fail("missing; install the app again");
  console.log(run);
  process.exit(0);
}

// Agents can start this with a different temporary folder from the one the app uses.
if (mac) process.env.TMPDIR = execFileSync("/usr/bin/getconf", ["DARWIN_USER_TEMP_DIR"], { encoding: "utf8" }).trim();
const { resolveSidecarClientEndpoint } = await import(pathToFileURL(found.sidecar).href);
const endpoints = (app) => ["runtime", "headless"].map((mode) =>
  resolveSidecarClientEndpoint({ channel: "stable", namespace: space.name, source: "packaged", mode, app }));
const daemon = endpoints("daemon");
// Lets the agent start the app in the background, without a window, when it isn't open.
const open = [...(mac ? ["-g", "-j", installed, "--args"] : []), "--headless", "--od-mcp-managed"];
const env = {
  ...process.env,
  ELECTRON_RUN_AS_NODE: "1",
  OD_DATA_DIR: path.join(data, "namespaces", space.name, "data"),
  OD_MCP_BOOTSTRAP_COMMAND: mac ? "/usr/bin/open" : installed,
  OD_MCP_BOOTSTRAP_ARGS: JSON.stringify(open),
  OD_MCP_DISCOVERY: JSON.stringify({ daemon, desktop: endpoints("desktop") }),
  OD_SIDECAR_CLIENT_ENDPOINT: daemon[0],
};
const start = (stdio) => spawn(found.run, [found.cli, "mcp"], { env, stdio, windowsHide: true });

const answers = (endpoint) => new Promise((resolve) => {
  const socket = net.connect(endpoint, () => { socket.destroy(); resolve(true); });
  socket.on("error", () => resolve(false));
});

const running = (await Promise.all(daemon.map(answers))).includes(true);
// dev status lists Cursor's servers, which starts them. Looking mustn't open the app.
if (!running && !checking && process.env.PATH?.includes("dialectic-dev-status")) process.exit(1);

if (checking) {
  if (!running && !process.argv.includes("--start")) {
    console.log(`ready, version ${found.version}`);
    process.exit(0);
  }
  const child = start(["pipe", "pipe", "ignore"]);
  const stop = (code, message) => { console.log(message); child.kill(); process.exit(code); };
  const send = (message) => child.stdin.write(`${JSON.stringify({ jsonrpc: "2.0", ...message })}\n`);
  setTimeout(() => stop(1, "the app didn't answer"), 75_000);
  child.on("error", () => stop(1, "the app didn't start"));
  child.on("exit", () => stop(1, "the app didn't answer"));
  let text = "";
  child.stdout.on("data", (chunk) => {
    text += chunk;
    if (!text.includes("\n")) return;
    const { result } = JSON.parse(text.split("\n")[0]);
    if (result?.serverInfo) stop(0, `connected, version ${found.version}`);
    stop(1, "the app gave an unexpected answer");
  });
  const clientInfo = { name: "dialectic-dev", version: "1" };
  send({ id: 1, method: "initialize", params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo } });
} else {
  const child = start("inherit");
  child.on("error", (error) => fail(error.message));
  child.on("exit", (code, signal) => process.exit(signal ? 1 : code));
  for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) process.on(signal, () => child.kill(signal));
}
EOF
}

open_design_file() { echo "$HOME/.local/share/dialectic/open-design.mjs"; }

# Runs before the checks, which then only read these two files.
find_open_design() {
  rm -f "$TMP"/open-design-runner
  [ "$OS" != linux ] && has node || return
  open_design_launcher >"$TMP/open-design.mjs"
  node "$TMP/open-design.mjs" --runner 2>/dev/null >"$TMP/open-design-runner"
  [ -s "$TMP/open-design-runner" ] || rm "$TMP/open-design-runner"
}
open_design_runner() { [ -f "$TMP/open-design-runner" ] && first_line <"$TMP/open-design-runner"; }

# run_open_design <seconds> <launcher options>
run_open_design() {
  local seconds=$1 runner
  shift
  runner=$(open_design_runner)
  [ "$OS" = windows ] && runner=$(cygpath -u "$runner")
  limit "$seconds" env ELECTRON_RUN_AS_NODE=1 "$runner" "$TMP/open-design.mjs" "$@" 2>/dev/null
}

check_open_design() {
  local answer
  [ "$OS" = linux ] && return
  if ! has node; then
    put open-design wait "after Node.js is installed"
  elif [ -z "$(open_design_runner)" ]; then
    put open-design todo "not installed, or never opened"
  else
    answer=$(run_open_design 20 --check)
    case "$answer" in
      ready* | connected*) put open-design ok "$answer" ;;
      *) put open-design todo "${answer:-no answer from the app}" ;;
    esac
  fi
}

# Whether an agent starts the launcher: prints ok, old or missing.
open_design_entry() {
  node -e '
    const fs = require("fs");
    const os = require("os");
    const path = require("path");
    const [agent, run, file, codex] = process.argv.slice(1);
    const read = (name) => { try { return JSON.parse(fs.readFileSync(name, "utf8")); } catch { return null; } };
    const same = (a, b) => path.resolve(a ?? "").toLowerCase() === path.resolve(b ?? "").toLowerCase();
    let entry, shadow;
    if (agent === "claude") {
      const config = read(path.join(process.env.CLAUDE_CONFIG_DIR || os.homedir(), ".claude.json"));
      entry = config?.mcpServers?.["open-design"];
      // One added for this folder only wins over the one for every folder.
      shadow = Object.entries(config?.projects ?? {})
        .some(([dir, p]) => same(dir, process.cwd()) && p.mcpServers?.["open-design"]);
    } else if (agent === "codex") {
      const server = (read(codex) ?? []).find((s) => s.name === "open-design");
      entry = server && { ...server.transport, off: !server.enabled };
    } else {
      entry = read(path.join(os.homedir(), ".cursor/mcp.json"))?.mcpServers?.["open-design"];
    }
    const good = entry && !entry.off && same(entry.command, run) && entry.args?.length === 1 &&
      same(entry.args[0], file) && entry.env?.ELECTRON_RUN_AS_NODE === "1";
    console.log(shadow || (entry && !good) ? "old" : good ? "ok" : "missing");
  ' "$1" "$(open_design_runner)" "$(open_design_file)" "$TMP/codex.json"
}

check_open_design_in() {
  local entry
  [ "$OS" = linux ] && return
  if ! has "$(agent_bin "$1")"; then
    put "$1-open-design" wait "after it's installed"
  elif ! has node; then
    put "$1-open-design" wait "after Node.js is installed"
  elif [ -z "$(open_design_runner)" ]; then
    put "$1-open-design" wait "after the Open Design app is installed"
  else
    entry=$(open_design_entry "$1")
    if [ "$entry" = missing ]; then
      put "$1-open-design" todo "not connected"
    elif [ "$entry" = ok ] && cmp -s "$TMP/open-design.mjs" "$(open_design_file)"; then
      put "$1-open-design" ok "connected"
    else
      put "$1-open-design" todo "an old connection that can stop working"
    fi
  fi
}

open_design_needs_connecting() {
  local agent
  [ -n "$(open_design_runner)" ] || return 1
  for agent in $AGENTS; do pending "$agent-open-design" && return 0; done
  return 1
}

# add_open_design <agent> <runner> <launcher>
add_open_design() {
  case "$1" in
    claude)
      claude mcp remove --scope local open-design
      claude mcp remove --scope user open-design
      claude mcp add --scope user open-design -e ELECTRON_RUN_AS_NODE=1 -- "$2" "$3"
      ;;
    codex)
      codex mcp remove open-design
      codex mcp add open-design --env ELECTRON_RUN_AS_NODE=1 -- "$2" "$3"
      ;;
    # Cursor has no command for this. Never write over a file that can't be read.
    cursor)
      node -e '
        const fs = require("fs");
        const path = require("path");
        const [command, launcher] = process.argv.slice(1);
        const file = path.join(require("os").homedir(), ".cursor/mcp.json");
        const config = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : {};
        config.mcpServers = {
          ...config.mcpServers,
          "open-design": { command, args: [launcher], env: { ELECTRON_RUN_AS_NODE: "1" } },
        };
        fs.mkdirSync(path.dirname(file), { recursive: true });
        fs.writeFileSync(file, JSON.stringify(config, null, 2) + "\n");
      ' "$2" "$3"
      ;;
  esac </dev/null >/dev/null 2>&1
}

connect_open_design() {
  local agent runner file answer
  title "Connecting Open Design"
  runner=$(open_design_runner)
  file=$(open_design_file)
  mkdir -p "$(dirname "$file")" && cp "$TMP/open-design.mjs" "$file" || return
  [ "$OS" = windows ] && file=$(cygpath -w "$file")
  for agent in $AGENTS; do
    has "$(agent_bin "$agent")" && pending "$agent-open-design" || continue
    if add_open_design "$agent" "$runner" "$file"; then
      good "$(agent_name "$agent") connected"
    else
      bad "$(agent_name "$agent") couldn't be connected"
    fi
  done
  say "  Testing it. This can start Open Design in the background..."
  answer=$(run_open_design 80 --check --start)
  case "$answer" in
    connected*) good "Open Design answered (${answer#connected, })" ;;
    *) bad "Open Design didn't answer. Open the app, then run dev status." ;;
  esac
  note "Restart any coding agent that's open, so it sees Open Design."
}

get_open_design() {
  local app
  title "Open Design"
  say "  The team's designs live in the Open Design desktop app."
  app="$(cygpath -u "${LOCALAPPDATA:-}" 2>/dev/null)/Programs/Open Design/Open Design.exe"
  if [ "$OS" = mac ] && open -a "Open Design" 2>/dev/null; then
    say "  You have the app, so I opened it."
  elif [ "$OS" = windows ] && [ -f "$app" ]; then
    "$app" >/dev/null 2>&1 &
    say "  You have the app, so I opened it."
  else
    press_enter "to open the download page" || return
    open_url https://open-design.ai/download/
    say "  Install the app, then open it."
  fi
  say "  In the app, sign in with the email address the team invited, and pick the team's workspace."
  press_enter "once you've done that" || return
  find_open_design
  if [ -n "$(open_design_runner)" ]; then
    connect_open_design
  else
    warn "I couldn't find the app yet. Open it once, then run dev setup again."
  fi
}

check_command() {
  if dev_works_here; then
    put command ok "installed"
  elif is_our_command "$(command_file)" && has_profile_block; then
    put command ok "installed; open a new terminal to use it"
  else
    put command warn "not installed; use ./dev.sh instead"
  fi
}

# Servers list the environment variables they need in env_vars. An agent can call a server
# ready without them, so look for ourselves. Prints names, never values.
check_server_keys() {
  local server names
  has node || return
  while read -r server names; do
    if is "$1-mcp-$server" ok || [ "$DETAIL" = "not connecting" ]; then
      put "$1-mcp-$server" todo "needs the environment variable $names"
    fi
  done <"$TMP/server-keys"
}

run_group() {
  case "$1" in
    tools)
      check_git &
      check_github &
      check_node &
      check_uv &
      check_open_design &
      ;;
    project)
      check_web_deps &
      check_api_deps &
      check_env env-web web/.env.local web/.env.example &
      check_env env-api api/.env api/.env.example &
      check_skills &
      check_command &
      ;;
    updates) check_updates ;;
    claude | codex | cursor)
      "check_$1"
      check_server_keys "$1"
      check_open_design_in "$1"
      ;;
  esac
  wait
}

# run_checks <group>...: groups run side by side, with a spinner.
run_checks() {
  # shellcheck disable=SC1003
  local group pids="" pid i=0 frames='|/-\' alive old=()
  for group in "$@"; do
    case "$group" in
      tools) old+=("$TMP"/git "$TMP"/github "$TMP"/node "$TMP"/uv "$TMP"/open-design) ;;
      project) old+=("$TMP"/web-deps "$TMP"/api-deps "$TMP"/env-* "$TMP"/skills "$TMP"/command) ;;
      updates) old+=("$TMP"/update-*) ;;
      *) old+=("$TMP/$group"-*) ;;
    esac
  done
  rm -f "${old[@]}"
  # The groups read what these two find.
  find_open_design &
  read_repo_config
  wait $!
  for group in "$@"; do
    run_group "$group" 2>/dev/null &
    pids="$pids $!"
  done
  if [ "$INTERACTIVE" = 1 ]; then
    printf '\033[?25l'
    while :; do
      alive=0
      for pid in $pids; do kill -0 "$pid" 2>/dev/null && alive=1; done
      [ "$alive" = 1 ] || break
      printf '\r  %s Checking your setup...' "${frames:i++%4:1}"
      sleep 0.1
    done
    printf '\r\033[K\033[?25h'
  fi
  # shellcheck disable=SC2086
  wait $pids
}

run_all_checks() {
  # shellcheck disable=SC2086
  run_checks tools project $AGENTS
}

# ---------------------------------------------------------------- report

# rows: every check in display order, as "id|label". A line without | is a heading.
rows() {
  local agent server
  echo "Your computer"
  echo "git|Git identity"
  echo "github|GitHub access"
  echo "node|Node.js"
  echo "uv|uv (Python)"
  [ "$OS" = linux ] || echo "open-design|Open Design app"
  echo "Project"
  echo "web-deps|Web packages"
  echo "api-deps|API packages"
  echo "env-web|web/.env.local"
  echo "env-api|api/.env"
  echo "skills|Shared skills"
  echo "command|dev command"
  for agent in $AGENTS; do
    name_of "$agent" && echo "$NAME"
    echo "$agent-cli|Terminal version"
    echo "$agent-account|Account"
    for server in $(servers_for "$agent"); do name_of "$server" && echo "$agent-mcp-$server|$NAME server"; done
    [ "$OS" = linux ] || echo "$agent-open-design|Open Design server"
    echo "$agent-plugins|Plugins"
    [ "$agent" = codex ] && echo "codex-plugins-hook|Plugin hook"
    [ "$agent" = cursor ] && echo "cursor-editor|Cursor app"
  done
  return 0
}

# print_report [rows function]
print_report() {
  local id label
  while IFS='|' read -r id label; do
    if [ -z "$label" ]; then
      title "$id"
      continue
    fi
    printf -v label '%-20s' "$label"
    load "$id"
    case "$STATE" in
      ok) good "$label ${DIM}$DETAIL${RESET}" ;;
      warn) warn "$label $DETAIL" ;;
      wait) printf '  %s· %s %s%s\n' "$DIM" "$label" "$DETAIL" "$RESET" ;;
      *) bad "$label $DETAIL" ;;
    esac
  done <<EOF
$("${1:-rows}")
EOF
}

# blockers [rows function]: everything that still blocks, as "id|label".
blockers() {
  local id label heading=""
  while IFS='|' read -r id label; do
    if [ -z "$label" ]; then heading=$id; else pending "$id" && echo "$id|$heading: $label"; fi
  done <<EOF
$("${1:-rows}")
EOF
  if ! has node; then echo "node-first|MCP servers and plugins: checked once Node.js is installed"; fi
}

# ---------------------------------------------------------------- choosing agents

# Arrow keys or j/k move, space toggles, Enter confirms.
choose_agents() {
  local cursor=0 key rest agent i mark count=3 on
  # shellcheck disable=SC2206
  local list=($ALL_AGENTS)
  local picked=(0 0 0)
  for i in 0 1 2; do has_agent "${list[$i]}" && picked[i]=1; done
  title "Which coding agents do you use?"
  note "Up/down to move, space to select, Enter to confirm. Pick as many as you like."
  printf '\033[?25l'
  while :; do
    for i in 0 1 2; do
      mark="[ ]"
      [ "${picked[$i]}" = 1 ] && mark="[${GREEN}x${RESET}]"
      if [ "$i" = "$cursor" ]; then
        printf '\r\033[K  %s>%s %s %s%s%s\n' "$CYAN" "$RESET" "$mark" "$BOLD" "$(agent_name "${list[$i]}")" "$RESET"
      else
        printf '\r\033[K    %s %s\n' "$mark" "$(agent_name "${list[$i]}")"
      fi
    done
    IFS= read -rsn1 key || key=""
    if [ "$key" = $'\033' ]; then
      IFS= read -rsn2 -t 1 rest
      case "$rest" in "[A" | "OA") key=k ;; "[B" | "OB") key=j ;; *) key=other ;; esac
    fi
    case "$key" in
      k) cursor=$(((cursor + count - 1) % count)) ;;
      j) cursor=$(((cursor + 1) % count)) ;;
      " ") picked[cursor]=$((1 - picked[cursor])) ;;
      "")
        on=$((picked[0] + picked[1] + picked[2]))
        # Enter with nothing ticked picks the highlighted one.
        [ "$on" = 0 ] && picked[cursor]=1
        break
        ;;
    esac
    printf '\033[%dA' "$count"
  done
  printf '\033[?25h'
  AGENTS=""
  for i in 0 1 2; do
    agent=${list[$i]}
    [ "${picked[$i]}" = 1 ] && AGENTS="${AGENTS:+$AGENTS }$agent"
  done
}

# ---------------------------------------------------------------- installing

# Download an installer completely before running it, so a dropped connection can't
# run half a script.
run_installer() {
  local url=$1 shell=$2
  say "  ${DIM}Downloading $url${RESET}"
  curl -fsSL --retry 2 "$url" -o "$TMP/installer" || return 1
  "$shell" "$TMP/installer"
}

winget_install() {
  run winget.exe install --id "$1" --exact --source winget \
    --accept-source-agreements --accept-package-agreements
}

winget_id() {
  case "$1" in
    node) echo "OpenJS.NodeJS.$NODE_MAJOR" ;;
    uv) echo astral-sh.uv ;;
    gh) echo GitHub.cli ;;
    claude) echo Anthropic.ClaudeCode ;;
    codex) echo OpenAI.Codex ;;
  esac
}

install_node() {
  local nvm="${NVM_DIR:-$HOME/.nvm}/nvm.sh"
  if [ "$OS" = windows ]; then
    winget_install "$(winget_id node)"
  elif [ -s "$nvm" ]; then
    # shellcheck disable=SC1090
    (. "$nvm" --no-use && nvm install "$NODE_MAJOR")
  elif has brew; then
    run brew install "node@$NODE_MAJOR"
  else
    run_installer "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" bash || return 1
    # shellcheck disable=SC1090
    (. "$nvm" --no-use && nvm install "$NODE_MAJOR")
  fi
}

install_uv() {
  if [ "$OS" = windows ]; then
    winget_install "$(winget_id uv)"
  elif has brew; then
    run brew install uv
  else
    run_installer https://astral.sh/uv/install.sh sh
  fi
}

install_gh() {
  if [ "$OS" = windows ]; then
    winget_install "$(winget_id gh)"
  elif has brew; then
    run brew install gh
  else
    say "  Install the GitHub CLI from https://cli.github.com, then run setup again."
    return 1
  fi
}

install_claude() {
  if [ "$OS" = windows ]; then
    winget_install "$(winget_id claude)"
  elif has brew; then
    run brew install --cask claude-code
  else
    run_installer https://claude.ai/install.sh bash
  fi
}

install_codex() {
  if [ "$OS" = windows ]; then
    winget_install "$(winget_id codex)"
  elif has brew; then
    run brew install --cask codex
  else
    run_installer https://chatgpt.com/codex/install.sh sh
  fi
}

install_cursor() {
  if [ "$OS" = windows ]; then
    # shellcheck disable=SC2016
    run env -u PSModulePath powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \
      "irm 'https://cursor.com/install?win32=true' | iex"
  elif has brew; then
    run brew install --cask cursor-cli
  else
    run_installer https://cursor.com/install bash
  fi
}

# install <function suffix> <name>: one failed install never stops the others. Some
# installers report success when they failed, so look for the tool itself.
install() {
  local code found=0
  title "Installing $2"
  "install_$1"
  code=$?
  refresh_path
  case "$1" in
    node) [ "$(node_major || echo 0)" -ge "$NODE_MAJOR" ] 2>/dev/null && found=1 ;;
    cursor) has "$(agent_bin cursor)" && found=1 ;;
    *) has "$1" && found=1 ;;
  esac
  if [ "$found" = 1 ]; then
    good "$2 installed"
  elif [ "$code" = 0 ]; then
    bad "$2 can't be found after installing. Check the messages above, or open a new terminal and run setup again."
  else
    bad "$2 didn't install. The messages above say why."
  fi
}

install_web_packages() {
  title "Installing web packages"
  if (cd web && run npm ci); then good "Web packages installed"; else bad "npm ci failed"; fi
}

install_api_packages() {
  title "Installing API packages"
  if (cd api && run uv sync --locked); then good "API packages installed"; else bad "uv sync failed"; fi
}

fix_skills() {
  # A Windows checkout without symlink support leaves a small text file holding the
  # link's target. Only ever replace that file or a missing one.
  if [ -e .claude/skills ] || [ -L .claude/skills ]; then
    if [ -d .claude/skills ] && [ ! -L .claude/skills ]; then
      bad ".claude/skills is a real folder. Move anything you need out of it, delete it and run setup again."
      return 1
    fi
    rm -f .claude/skills
  fi
  git config --local core.symlinks true
  MSYS=winsymlinks:nativestrict git checkout -- .claude/skills
  if [ -f .claude/skills/add-shared-tool/SKILL.md ]; then
    good "Shared skills linked"
    return
  fi
  bad "Windows didn't allow the link. Turn on Developer Mode, then run setup again."
  if [ "$OS" = windows ] && press_enter "to open the Developer Mode settings"; then
    open_url "ms-settings:developers"
  fi
}

fix_codex_plugins() {
  local plugin source
  codex_plugins >"$TMP/codex-plugin-findings"
  for plugin in $(codex_plugins_that missing); do
    source=$(node -e '
      const { repo, ref } = require("./.ai/codex-plugins.json")[process.argv[1]];
      console.log(repo + " " + ref);
    ' "$plugin" | tr -d '\r')
    # Codex refuses to add a marketplace it already has at another version.
    if ! codex plugin marketplace add "${source% *}" --ref "${source#* }" </dev/null >/dev/null 2>&1; then
      codex plugin marketplace remove "${plugin#*@}" </dev/null >/dev/null 2>&1
      run codex plugin marketplace add "${source% *}" --ref "${source#* }" </dev/null
    fi
    if run codex plugin add "$plugin" </dev/null; then good "$plugin installed"; else bad "$plugin didn't install"; fi
  done
}

# Removing something is never covered by --yes, so this always asks.
offer_to_remove_extra_plugins() {
  local plugin
  codex_plugins >"$TMP/codex-plugin-findings"
  grep -q '^missing ' "$TMP/codex-plugin-findings" && return
  for plugin in $(codex_plugins_that extra); do
    title "Another edition of a plugin the team uses"
    say "  Codex also has $plugin, so its skills show up twice."
    say "  Removing it affects all your Codex projects. The team's edition stays."
    if ASSUME_YES=0 ask "Remove $plugin?"; then
      if run codex plugin remove "$plugin" </dev/null; then good "$plugin removed"; else bad "$plugin wasn't removed"; fi
    fi
  done
}

# Point Claude Code at the version of a plugin source that .claude/settings.json asks for.
use_claude_marketplace() {
  local name=$1 source
  source=$(node -e '
    const { extraKnownMarketplaces = {} } = JSON.parse(require("fs").readFileSync(".claude/settings.json", "utf8"));
    const { repo, ref } = extraKnownMarketplaces[process.argv[1]]?.source ?? {};
    if (repo) console.log(ref ? `${repo}@${ref}` : repo);
  ' "$name" | tr -d '\r')
  [ -n "$source" ] || return 0
  # Local scope keeps this out of the committed settings. Claude refuses if the person's own
  # settings name another version. Always pass a scope to remove: without one it also edits
  # the committed file.
  if ! claude plugin marketplace add "$source" --scope local </dev/null >/dev/null 2>&1; then
    claude plugin marketplace remove "$name" --scope user </dev/null >/dev/null 2>&1
    run claude plugin marketplace add "$source" --scope local </dev/null
  fi
}

fix_claude_plugins() {
  local plugin
  list_claude_plugins >"$TMP/claude-plugins.json"
  claude_missing_plugins "$TMP/claude-plugins.json" >"$TMP/claude-missing-plugins"
  while read -r plugin; do
    use_claude_marketplace "${plugin#*@}"
    # Local scope keeps the change out of the committed .claude/settings.json.
    if run claude plugin install "$plugin" --scope local </dev/null; then good "$plugin installed"; else bad "$plugin didn't install. If Claude Code is old, run dev update first."; fi
  done <"$TMP/claude-missing-plugins"
}

# env_fill <file> <name> <value>: fill a blank value, or add the variable if it isn't there.
env_fill() {
  [ -n "$(blank_env "$1" <<<"$2=")" ] || return 0
  awk -v key="$2" -v value="$3" '
    index($0, key "=") == 1 { print key "=" value; done = 1; next }
    { print }
    END { if (!done) print key "=" value }
  ' "$1" >"$TMP/env" && cat "$TMP/env" >"$1"
}

create_env_files() {
  local url
  url="https://$(supabase_ref).supabase.co"
  [ -f web/.env.local ] || { cp web/.env.example web/.env.local && good "Created web/.env.local"; }
  [ -f api/.env ] || { cp api/.env.example api/.env && chmod 600 api/.env && good "Created api/.env"; }
  # The project URL is public and already in .ai/mcp.servers.json.
  env_fill web/.env.local NEXT_PUBLIC_SUPABASE_URL "$url"
  env_fill web/.env.local NEXT_PUBLIC_API_URL "http://localhost:8000"
  env_fill api/.env SUPABASE_URL "$url"
}

# ---------------------------------------------------------------- the dev command

# The dev command is a small script in a folder on PATH, not a shell function, because
# terminals that are already open find a new script but don't read their profile again.
command_file() {
  if [ "$OS" = windows ]; then
    [ -n "${LOCALAPPDATA:-}" ] && echo "$(cygpath -u "$LOCALAPPDATA")/Microsoft/WindowsApps/dev"
  else
    echo "$HOME/.local/bin/dev"
  fi
}

profile_file() {
  [ "$OS" = windows ] && echo "$HOME/.bashrc" && return
  case "${SHELL:-}" in
    */zsh) echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    */bash) if [ "$OS" = mac ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi ;;
  esac
}

has_profile_block() { grep -qxF "$BLOCK_BEGIN" "$(profile_file)" 2>/dev/null; }
is_our_command() { [ -f "$1" ] && grep -q "dialectic dev command" "$1"; }

# What typing dev runs in the terminal this script was started from, if anything.
dev_here() { (PATH=${ORIGINAL_PATH:-$PATH} && hash -r && command -v dev); }
dev_works_here() { is_our_command "$(dev_here)"; }
dev_name() { if dev_works_here; then echo dev; else echo ./dev.sh; fi; }

# shell_block <profile>
shell_block() {
  local dir old new_path=$ORIGINAL_PATH
  old=$(sed -n "/^$BLOCK_BEGIN\$/,/^$BLOCK_END\$/p" "$1")
  echo "$BLOCK_BEGIN"
  # The dev command is in this folder, so make sure every new terminal has it.
  dir="$HOME/.local/bin"
  echo "case \":\$PATH:\" in *\":$dir:\"*) ;; *) export PATH=\"$dir:\$PATH\" ;; esac"
  new_path="$dir:$new_path"
  # Folders with tools this setup uses that a new terminal wouldn't find by itself. Once
  # the block has such a line, this terminal's PATH has the folder too, so keep the line.
  for dir in "$BREW_HOME/bin" "$BREW_HOME/opt/node@$NODE_MAJOR/bin"; do
    if ! printf '%s\n' "$old" | grep -qF "export PATH=\"$dir:"; then
      [ -d "$dir" ] || continue
      case ":$new_path:" in *":$dir:"*) continue ;; esac
      # Leave the Node a new terminal finds alone if it is new enough.
      case "$dir" in *node@*) [ "$(PATH=$new_path node_major || echo 0)" -ge "$NODE_MAJOR" ] 2>/dev/null && continue ;; esac
    fi
    echo "export PATH=\"$dir:\$PATH\""
    new_path="$dir:$new_path"
  done
  echo "$BLOCK_END"
}

# Replace our block in a shell profile, or append it. Everything else stays as it is.
write_shell_block() {
  local file=$1
  touch "$file" || return 1
  awk -v begin="$BLOCK_BEGIN" -v end="$BLOCK_END" '
    $0 == begin { skip = 1 }
    !skip { print }
    $0 == end { skip = 0 }
  ' "$file" >"$TMP/profile" || return 1
  shell_block "$file" >>"$TMP/profile"
  # Write through the existing file, so a profile that is a symlink stays one.
  cat "$TMP/profile" >"$file"
}

write_command() {
  cat >"$1" <<'EOF' && chmod +x "$1"
#!/usr/bin/env bash
# dialectic dev command: runs dev.sh from the copy of the repo you're in.
dir=$PWD
while [ -n "$dir" ]; do
  if [ -f "$dir/dev.sh" ] && [ -f "$dir/.ai/mcp.servers.json" ]; then
    exec bash "$dir/dev.sh" "$@"
  fi
  dir=${dir%/*}
done
echo "dev: run this inside the Dialectic.ai repo" >&2
exit 1
EOF
}

# PowerShell and cmd both find .cmd files in this folder, which Windows puts on every
# user's PATH. A PowerShell profile would need a looser script execution policy.
write_windows_command() {
  local bash_exe
  bash_exe="$(cygpath -w / | sed 's/\\$//')\\bin\\bash.exe"
  {
    echo '@echo off'
    echo 'rem dialectic dev command'
    echo 'setlocal'
    echo 'set "DIR=%CD%"'
    echo ':up'
    echo 'if exist "%DIR%\dev.sh" if exist "%DIR%\.ai\mcp.servers.json" goto run'
    echo 'for %%I in ("%DIR%\..") do set "PARENT=%%~fI"'
    echo 'if /I "%PARENT%"=="%DIR%" goto none'
    echo 'set "DIR=%PARENT%"'
    echo 'goto up'
    echo ':run'
    echo "\"$bash_exe\" \"%DIR%\\dev.sh\" %*"
    echo 'exit /b %ERRORLEVEL%'
    echo ':none'
    echo 'echo dev: run this inside the Dialectic.ai repo 1>&2'
    echo 'exit /b 1'
  } | sed 's/$/\r/' >"$1"
}

install_command() {
  local file other profile
  file=$(command_file)
  [ -n "$file" ] || return
  for other in "$file" "$(dev_here)"; do
    if [ -e "$other" ] && ! is_our_command "$other"; then
      warn "You already have a different dev command at $other. Use ./dev.sh instead."
      return
    fi
  done
  mkdir -p "$(dirname "$file")" && write_command "$file" || return
  [ "$OS" = windows ] && write_windows_command "$file.cmd"
  profile=$(profile_file)
  if [ -n "$profile" ]; then
    write_shell_block "$profile"
  elif ! dev_works_here; then
    warn "Add $(dirname "$file") to your PATH to use dev."
  fi
  good "Added the dev command"
}

# Runs last in setup. A script can't change the PATH of the terminal that started it, so if
# dev doesn't work there yet, put a new shell in its place.
make_dev_work_here() {
  if ! is_our_command "$(command_file)" || dev_works_here; then return; fi
  if [ "$INTERACTIVE" = 0 ] || [ "$OS" = windows ] || [ -z "$(profile_file)" ]; then
    say "  Open a new terminal to use the dev command."
    return
  fi
  say
  say "  Reloading your shell, so you can type dev in this terminal."
  rm -rf "$TMP"
  cd "$START_DIR" || return
  export PATH=$ORIGINAL_PATH
  # Bash on a Mac reads .bash_profile only as a login shell.
  if [ "$OS" = mac ]; then exec "$SHELL" -l; else exec "$SHELL" -i; fi
}

# ---------------------------------------------------------------- signing in

sign_in_github() {
  title "GitHub"
  say "  You need GitHub access to push branches and open pull requests."
  if has gh && gh auth status --hostname github.com >/dev/null 2>&1; then
    run gh auth setup-git --hostname github.com
    check_github
    if is github todo; then
      bad "You're signed in to GitHub, but this account can't push here. Ask Hani for access."
    fi
    return
  fi
  has gh || install gh "the GitHub CLI"
  has gh || return
  press_enter "to sign in to GitHub in your browser" || return
  run gh auth login --hostname github.com --git-protocol https --web && gh auth setup-git --hostname github.com
}

set_git_identity() {
  local name email
  [ "$INTERACTIVE" = 1 ] || return
  title "Git identity"
  say "  Git puts a name and email on each commit. Use the email on your GitHub account."
  note "Press Enter to leave one blank for now."
  name=$(git config user.name)
  email=$(git config user.email)
  [ -n "$name" ] || { printf '  Your name: ' && read -r name; }
  [ -n "$email" ] || { printf '  Your email: ' && read -r email; }
  [ -n "$name" ] && git config --global user.name "$name"
  [ -n "$email" ] && git config --global user.email "$email"
  check_git
}

sign_in_account() {
  local agent=$1 name bin
  name=$(agent_name "$agent")
  bin=$(agent_bin "$agent")
  press_enter "to sign in to your $name account in your browser" || return
  case "$agent" in
    claude) run claude auth login ;;
    codex) run codex login ;;
    cursor) run "$bin" login ;;
  esac
}

# Servers of an agent whose detail matches a pattern.
servers_where() {
  local server
  for server in $(servers_for "$1"); do
    # shellcheck disable=SC2254
    if is "$1-mcp-$server" todo; then case "$(detail "$1-mcp-$server")" in $2) echo "$server" ;; esac; fi
  done
}

# Approving this repo's servers is each person's own decision, so the agent asks them.
approve_servers() {
  local agent=$1 names="" server servers
  case "$agent" in
    claude)
      servers=$(servers_where claude '*approval*')
      [ -n "$servers" ] || return
      say "  Claude Code has to trust this folder before it can use the project's MCP servers."
      say "  When it opens:"
      say "    1. Choose \"Yes, I trust this folder\". Press the down arrow first: No is selected."
      say "    2. Approve the project's MCP servers."
      say "    3. Type /exit to come back here."
      press_enter "to open Claude Code" && claude
      ;;
    codex)
      servers=$(servers_where codex '*trust*')
      [ -n "$servers" ] || is codex-plugins-hook todo || return
      say "  Codex needs your approval for the project's MCP servers and plugins."
      say "  When it opens, it asks about whichever of these you haven't answered:"
      say "    1. This folder: choose \"Trust and continue\"."
      say "    2. Hooks, which are scripts a plugin runs when a session starts. The team uses"
      say "       pstack's, which reminds Codex to use pstack for bigger tasks. Choose \"Trust all"
      say "       and continue\" if pstack's is the only new one, or \"Review hooks\" to read it."
      say "    3. Type /quit to come back here."
      press_enter "to open Codex" && codex
      ;;
    cursor)
      servers=$(servers_where cursor '*approval*')
      [ -n "$servers" ] || return
      for server in $servers; do names="${names:+$names, }$(service_name "$server")"; done
      say "  Cursor needs your approval to use this project's MCP servers: $names."
      [ "$INTERACTIVE" = 1 ] || return
      # --yes covers installs, not approvals.
      ASSUME_YES=0 ask "Approve them?" || return
      for server in $servers; do "$(agent_bin cursor)" mcp enable "$server" </dev/null; done
      ;;
  esac
}

# sign_in_server <agent> <server>
sign_in_server() {
  local agent=$1 server=$2 name
  name=$(service_name "$server")
  press_enter "to open the $name sign-in for $(agent_name "$agent") in your browser" || return
  if run "$(agent_bin "$agent")" mcp login "$server"; then
    good "$name sign-in finished"
  else
    bad "$name sign-in didn't finish. You can retry with: dev login $server"
  fi
}

# Cursor has no install command: it downloads the repo's plugins when it opens the repo.
download_cursor_plugins() {
  while is cursor-plugins todo; do
    title "Cursor plugins"
    say "  Cursor downloads the project's plugins when it opens this folder."
    say "  When it opens:"
    say "    1. If it asks whether you trust this folder, press a."
    say "    2. Wait about 10 seconds, then press Ctrl+C twice to come back here."
    press_enter "to open Cursor's terminal version" || return
    # Ctrl+C is how you leave Cursor, so it mustn't stop this script too.
    trap : INT
    "$(agent_bin cursor)"
    trap - INT
    run_checks cursor
  done
}

connect_cursor_app() {
  local mod="Ctrl"
  [ "$OS" = mac ] && mod="Cmd"
  title "Cursor app"
  say "  The app keeps its own sign-ins, separate from Cursor's terminal version."
  say "  When it opens:"
  say "    1. Open Cursor Settings ($mod+Shift+J), then Tools & MCP."
  say "    2. Turn on each project server and click Needs login where you see it."
  press_enter "to open this project in the Cursor app" || return
  case "$OS" in
    mac) open -a Cursor "$ROOT" ;;
    windows) "$(cygpath -u "$LOCALAPPDATA")/Programs/cursor/Cursor.exe" "$(cygpath -w "$ROOT")" >/dev/null 2>&1 & ;;
    *) cursor "$ROOT" ;;
  esac
  press_enter "once every server shows as connected"
}

sign_in_agent() {
  local agent=$1 server
  has "$(agent_bin "$agent")" || return
  if [ -z "$(blockers | grep "^$agent-" | grep -vE '^((claude|codex)-plugins|[a-z]*-open-design)\|')" ]; then return; fi
  title "Connecting $(agent_name "$agent")"
  is "$agent-account" todo && sign_in_account "$agent"
  approve_servers "$agent"
  run_checks "$agent"
  if [ -n "$(servers_where "$agent" '*approval*')$(servers_where "$agent" '*trust*')" ]; then
    warn "The project's servers aren't approved in $(agent_name "$agent") yet, so their sign-ins have to wait."
    note "Run dev setup again when you're ready to approve them."
  fi
  for server in $(servers_where "$agent" '*sign-in*'); do sign_in_server "$agent" "$server"; done
  for server in $(servers_where "$agent" '*not connecting*'); do
    warn "$(service_name "$server") isn't connecting. Check your internet, then run dev status."
  done
  for server in $(servers_where "$agent" '*environment variable*'); do
    warn "$(service_name "$server") $(detail "$agent-mcp-$server")."
    note "docs/ai/README.md says where to get it. Set it on your computer, then open a new terminal."
  done
  [ "$agent" = cursor ] || return 0
  is cursor-account ok && download_cursor_plugins
  if is cursor-editor todo; then connect_cursor_app; fi
}

fill_env_files() {
  local ref
  ref=$(supabase_ref)
  while is env-web todo || is env-api todo; do
    title "Supabase values"
    is env-web todo && bad "web/.env.local  $(detail env-web)"
    is env-api todo && bad "api/.env        $(detail env-api)"
    say
    say "  Publishable key:  Supabase dashboard > Project Settings > API Keys"
    say "  DATABASE_URL:     Supabase dashboard > Connect > Session pooler"
    say "                    (ask Hani for the database password)"
    note "Paste values into the files, not into this terminal or an AI chat."
    press_enter "to open the files and the Supabase dashboard" || return
    is env-web todo && open_file "$ROOT/web/.env.local"
    is env-api todo && open_file "$ROOT/api/.env"
    is env-web todo && open_url "https://supabase.com/dashboard/project/$ref/settings/api-keys"
    is env-api todo && open_url "https://supabase.com/dashboard/project/$ref?showConnect=true"
    press_enter "once you've saved the files" || return
    run_checks project
  done
}

# ---------------------------------------------------------------- updates
#
# dev update only changes this computer. Versions the team shares (packages, skills, MCP
# servers, Codex plugins) are set in the repo and moved by Dependabot or a PR, so here
# they are only brought in line with it.

# newer <a> <b>: is version a higher than version b?
newer() {
  local a b i IFS=.
  # shellcheck disable=SC2206
  a=($1) b=($2)
  for ((i = 0; i < ${#a[@]} || i < ${#b[@]}; i++)); do
    # 10# because 08 would otherwise be read as a wrong octal number.
    if ((10#${a[i]:-0} != 10#${b[i]:-0})); then ((10#${a[i]:-0} > 10#${b[i]:-0})) && return 0 || return 1; fi
  done
  return 1
}

first_version() {
  local text
  IFS= read -r -d '' text
  [[ $text =~ [0-9]+(\.[0-9]+)+ ]] && echo "${BASH_REMATCH[0]}"
}
fetch() { curl -fsSL --max-time 15 "$1" 2>/dev/null; }

# json_at <url> <path>: one value from a JSON page, such as versions.stable.
json_at() {
  fetch "$1" | node -e '
    const page = JSON.parse(require("fs").readFileSync(0, "utf8"));
    console.log(process.argv[1].split(".").reduce((value, key) => value?.[key], page) ?? "");
  ' "$2" 2>/dev/null
}

# How a tool was installed, because only that can update it.
tool_source() {
  local path
  path=$(command -v "$1")
  path=$(readlink -f "$path" 2>/dev/null || echo "$path")
  case "$path" in
    */Caskroom/*) path=${path#*/Caskroom/} && echo "cask ${path%%/*}" ;;
    */Cellar/*) path=${path#*/Cellar/} && echo "formula ${path%%/*}" ;;
    */versions/node/*/bin/node) echo nvm ;;
    *WinGet* | "/c/Program Files/"*) echo winget ;;
    *) echo self ;;
  esac
}

# The newest stable version that the tool's own source offers.
latest_version() {
  local tool=$1 source=$2 version=""
  case "$source" in
    cask\ *) json_at "https://formulae.brew.sh/api/cask/${source#* }.json" version && return ;;
    formula\ *) json_at "https://formulae.brew.sh/api/formula/${source#* }.json" versions.stable && return ;;
    winget)
      version=$(limit 30 winget.exe show --id "$(winget_id "$tool")" --exact --source winget \
        --accept-source-agreements 2>/dev/null | tr -d '\r' | sed -n 's/^Version: *//p' | head -1)
      [ -n "$version" ] && echo "$version" && return
      ;;
  esac
  case "$tool" in
    node) fetch "https://nodejs.org/dist/latest-v$NODE_MAJOR.x/SHASUMS256.txt" ;;
    uv) json_at https://pypi.org/pypi/uv/json info.version ;;
    gh) json_at https://api.github.com/repos/cli/cli/releases/latest tag_name ;;
    claude) json_at https://registry.npmjs.org/-/package/@anthropic-ai/claude-code/dist-tags stable ;;
    codex) json_at https://registry.npmjs.org/-/package/@openai/codex/dist-tags latest ;;
    cursor) fetch https://cursor.com/install | grep -oE 'downloads\.cursor\.com/lab/[0-9.]+' ;;
  esac
}

check_tool_update() {
  local tool=$1 bin=$1 have latest source
  [ "$tool" = cursor ] && bin=$(agent_bin cursor)
  if ! has "$bin"; then
    put "update-$tool" warn "not installed; run dev setup"
    return
  fi
  if [ "$tool" = node ]; then have=${NODE_VERSION#v}; else have=$(limit 20 "$bin" --version 2>/dev/null | first_version); fi
  if [ "$tool" = node ] && [ "${have%%.*}" != "$NODE_MAJOR" ]; then
    put update-node warn "$have; the project uses $NODE_MAJOR, so run dev setup"
    return
  fi
  if [ "$tool" = cursor ] && [ -e "$HOME/.cursor/grok-switch.json" ]; then
    put update-cursor warn "you switched it to Grok Build, so I left it alone"
    return
  fi
  source=$(tool_source "$bin")
  echo "$source" >"$TMP/update-$tool-source"
  latest=$(latest_version "$tool" "$source" | first_version)
  if [ -z "$latest" ] || [ -z "$have" ]; then
    put "update-$tool" warn "${have:-installed}; couldn't check for a newer version"
  elif ! newer "$latest" "$have"; then
    put "update-$tool" ok "$have is the latest"
  elif [ "$source" = nvm ] && [ -x "$(dirname "$(command -v node)")/../../v$latest/bin/node" ]; then
    put update-node warn "$latest is installed. Open a new terminal, or run: nvm use $NODE_MAJOR"
  elif [ "$source" = self ] && { [ "$tool" = node ] || [ "$tool" = gh ]; }; then
    put "update-$tool" warn "$latest is out; you have $have. Update it the way you installed it"
  else
    put "update-$tool" todo "$have to $latest"
  fi
}

# Plugins from .claude/settings.json, one line per installed copy:
# <plugin> <scope> <version> <address of the plugin.json the team uses>
# Takes the file that list_claude_plugins was saved to.
installed_claude_plugins() {
  node -e '
    const fs = require("fs");
    const path = require("path");
    const same = (a, b) => path.resolve(a).toLowerCase() === path.resolve(b).toLowerCase();
    const read = (file) => JSON.parse(fs.readFileSync(file, "utf8"));
    const home = process.env.CLAUDE_CONFIG_DIR || path.join(require("os").homedir(), ".claude");
    const { enabledPlugins = {}, extraKnownMarketplaces = {} } = read(".claude/settings.json");
    for (const p of JSON.parse(fs.readFileSync(0, "utf8"))) {
      if (!enabledPlugins[p.id] || (p.projectPath && !same(p.projectPath, process.cwd()))) continue;
      const [name, market] = p.id.split("@");
      let folder;
      try {
        folder = read(path.join(home, "plugins/marketplaces", market, ".claude-plugin/marketplace.json"))
          .plugins.find((entry) => entry.name === name).source;
      } catch {}
      const { repo, ref = "HEAD" } = extraKnownMarketplaces[market]?.source ?? {};
      const known = repo && typeof folder === "string";
      const url = `https://raw.githubusercontent.com/${repo}/${ref}/${path.posix.normalize(folder ?? "")}/.claude-plugin/plugin.json`;
      console.log(p.id, p.scope, p.version, known ? url : "unknown");
    }
  ' <"$1" 2>/dev/null
}

check_claude_plugin_updates() {
  local plugin scope have url latest outdated="" unknown=""
  has claude || { put update-claude-plugins warn "Claude Code isn't installed; run dev setup" && return; }
  # Not the file that check_claude uses, which can run at the same time.
  list_claude_plugins >"$TMP/plugins-to-update.json"
  if [ -n "$(claude_missing_plugins "$TMP/plugins-to-update.json")" ]; then
    put update-claude-plugins todo "some of the team's plugins are missing"
    return
  fi
  : >"$TMP/update-claude-plugin-list"
  while read -r plugin scope have url; do
    latest=$(json_at "$url" version)
    if [ -z "$latest" ]; then
      unknown="$unknown ${plugin%@*}"
    elif [ "$latest" != "$have" ]; then
      outdated="${outdated:+$outdated, }${plugin%@*} $have to $latest"
      echo "$plugin $scope" >>"$TMP/update-claude-plugin-list"
    fi
  done <<EOF
$(installed_claude_plugins "$TMP/plugins-to-update.json")
EOF
  if [ -n "$outdated" ]; then
    put update-claude-plugins todo "$outdated"
  elif [ -n "$unknown" ]; then
    put update-claude-plugins warn "couldn't check for newer versions of:$unknown"
  else
    put update-claude-plugins ok "the latest"
  fi
}

check_codex_plugin_updates() {
  local missing
  has codex || { put update-codex-plugins warn "Codex isn't installed; run dev setup" && return; }
  missing=$(codex_plugins | sed -n 's/^missing //p' | tr '\n' ' ')
  if [ -n "$missing" ]; then
    put update-codex-plugins todo "the team's version of ${missing% }"
  else
    put update-codex-plugins ok "the team's version"
  fi
}

# Is this copy of the code behind main? Only asks GitHub, so it changes nothing.
check_code_update() {
  local newest branch
  branch=$(git branch --show-current)
  newest=$(GIT_TERMINAL_PROMPT=0 limit 20 git ls-remote origin refs/heads/main 2>/dev/null | awk '{ print $1 }')
  if [ -z "$newest" ]; then
    put update-code warn "couldn't reach GitHub to check"
  elif git merge-base --is-ancestor "$newest" HEAD 2>/dev/null; then
    put update-code ok "has everything in main"
  elif [ "$branch" = main ]; then
    put update-code todo "get the newest main"
  else
    put update-code warn "main is ahead of your branch. To catch up: git fetch && git merge origin/main"
  fi
}

check_updates() {
  local tool
  # Reading versions needs Node.js. dev setup installs it.
  has node || return
  for tool in node uv gh $AGENTS; do check_tool_update "$tool" & done
  has_agent claude && check_claude_plugin_updates &
  has_agent codex && check_codex_plugin_updates &
  check_code_update &
  put update-shared ok "come with the code"
  wait
}

update_rows() {
  local agent
  echo "Your tools"
  echo "update-node|Node.js"
  echo "update-uv|uv (Python)"
  echo "update-gh|GitHub CLI"
  for agent in $AGENTS; do
    name_of "$agent"
    echo "update-$agent|$NAME"
    [ "$agent" = cursor ] || echo "update-$agent-plugins|$NAME plugins"
  done
  echo "This project"
  echo "update-code|Code"
  echo "web-deps|Web packages"
  echo "api-deps|API packages"
  echo "update-shared|Skills and MCPs"
}

update_tool() {
  local tool=$1 name=$2 source python
  source=$(cat "$TMP/update-$tool-source")
  title "Updating $name"
  case "$source" in
    cask\ *) run brew upgrade --cask "${source#* }" ;;
    formula\ *) run brew upgrade "${source#* }" ;;
    winget)
      run winget.exe upgrade --id "$(winget_id "$tool")" --exact --source winget \
        --accept-source-agreements --accept-package-agreements
      ;;
    nvm)
      # Carries over tools installed with npm install -g. New terminals use nvm's default.
      # shellcheck disable=SC1091
      (
        old=$(node -v)
        . "${NVM_DIR:-$HOME/.nvm}/nvm.sh" --no-use
        nvm install "$NODE_MAJOR" --reinstall-packages-from="$old" || exit 1
        case "$(nvm version default)" in "v$NODE_MAJOR".*) nvm alias default "$NODE_MAJOR" ;; esac
        nvm which "$NODE_MAJOR" >"$TMP/new-node"
      ) || return
      PATH="$(dirname "$(cat "$TMP/new-node")"):$PATH"
      note "Open a new terminal to use it."
      ;;
    *)
      case "$tool" in
        claude) run claude update ;;
        codex) run codex update ;;
        # Not "cursor-agent update": that can switch people to Grok Build, another product.
        cursor) if [ "$OS" = windows ]; then install_cursor; else run_installer https://cursor.com/install bash; fi ;;
        uv)
          python="$(dirname "$(command -v uv)")/python3"
          if uv self update --dry-run >/dev/null 2>&1; then
            run uv self update
          elif [ -x "$python" ] && "$python" -m pip show uv >/dev/null 2>&1; then
            run "$python" -m pip install --quiet --upgrade uv
          else
            say "  uv can't update itself here. Update it the way you installed it."
          fi
          ;;
      esac
      ;;
  esac
}

update_claude_plugins() {
  local plugin scope
  title "Updating Claude Code plugins"
  fix_claude_plugins
  [ -f "$TMP/update-claude-plugin-list" ] || return
  while read -r plugin scope; do
    use_claude_marketplace "${plugin#*@}"
    run claude plugin marketplace update "${plugin#*@}" </dev/null
    run claude plugin update "$plugin" --scope "$scope" </dev/null
  done <"$TMP/update-claude-plugin-list"
}

# ---------------------------------------------------------------- commands

pick_saved_or_installed() {
  local agent
  [ -n "$AGENTS" ] && return
  AGENTS=$(saved_agents)
  [ -n "$AGENTS" ] && return
  for agent in $ALL_AGENTS; do
    has "$(agent_bin "$agent")" && AGENTS="${AGENTS:+$AGENTS }$agent"
  done
}

finish() {
  local left id label
  left=$(blockers)
  if [ -z "$left" ]; then
    title "${GREEN}You're ready to build.${RESET}"
    say "  Run dev start to open the app, or dev help to see everything."
    return 0
  fi
  title "Still to do"
  while IFS='|' read -r id label; do bad "$label"; done <<EOF
$left
EOF
  say
  say "  Run dev setup again any time. It only does what's left."
  return 1
}

cmd_status() {
  local updates id label
  pick_saved_or_installed
  [ "$INTERACTIVE" = 1 ] || say "Checking your setup..."
  # shellcheck disable=SC2086
  run_checks tools project updates $AGENTS
  print_report
  updates=$(blockers update_rows | sed -n 's/^\(update-[^|]*\)|.*: /\1|/p')
  if [ -n "$updates" ]; then
    title "Updates available"
    while IFS='|' read -r id label; do warn "$(printf '%-20s' "$label") $(detail "$id")"; done <<EOF
$updates
EOF
    say "  Run dev update to get them."
  fi
  [ -n "$AGENTS" ] || warn "No coding agent found. Run dev setup to choose one."
  if [ -z "$(blockers)" ] && [ -n "$AGENTS" ]; then
    title "${GREEN}You're ready to build.${RESET}"
    return 0
  fi
  printf '\n  Run %sdev setup%s to fix what is marked %s✘%s.\n' "$BOLD" "$RESET" "$RED" "$RESET"
  return 1
}

cmd_setup() {
  local agent plan=""
  title "Dialectic.ai developer setup"
  say "  This checks your computer, installs what's missing and signs you in."
  say "  It's safe to stop with Ctrl+C and run again."

  if [ -z "$AGENTS" ]; then
    AGENTS=$(saved_agents)
    if [ -z "$AGENTS" ] || [ "$RECHOOSE" = 1 ]; then
      if [ "$INTERACTIVE" = 0 ]; then
        bad "Say which agents you use, for example: ./dev.sh setup --agent claude,codex"
        return 2
      fi
      choose_agents
    fi
  fi
  git config --local dialectic.dev-agents "$AGENTS"

  title "Checking what you already have"
  run_all_checks
  print_report

  if is command warn && [ -n "$(command_file)" ]; then
    # People who said yes to an earlier version have the block in their profile already.
    if has_profile_block ||
      ask "Add a dev command, so you can type dev instead of ./dev.sh?"; then install_command; fi
    check_command
  fi

  if [ -z "$(blockers)" ]; then
    title "${GREEN}You're already set up. Nothing to do.${RESET}"
    say "  Run dev start to open the app, or dev help to see everything."
    return 0
  fi

  # One list, one confirmation.
  pending node && plan="$plan
    Node.js $NODE_MAJOR"
  pending uv && plan="$plan
    uv, which also installs Python"
  for agent in $AGENTS; do
    pending "$agent-cli" && plan="$plan
    $(agent_name "$agent")'s terminal version"
  done
  pending web-deps && plan="$plan
    Web packages (npm ci)"
  pending api-deps && plan="$plan
    API packages (uv sync)"
  if [ ! -f web/.env.local ] || [ ! -f api/.env ]; then plan="$plan
    .env files, copied from the examples"; fi
  pending skills && plan="$plan
    The link that shows Claude Code the shared skills"
  has_agent claude && pending claude-plugins && plan="$plan
    Claude Code plugins this repo uses"
  has_agent codex && pending codex-plugins && plan="$plan
    Codex plugins this repo uses"
  open_design_needs_connecting && plan="$plan
    Open Design's connection to your coding agents"

  if [ -n "$plan" ]; then
    title "I'll install or create:"
    say "${plan#
}"
    note "Installing accepts each package's own license terms."
    if ask "Go ahead?"; then
      pending node && install node "Node.js $NODE_MAJOR"
      pending uv && install uv "uv"
      for agent in $AGENTS; do
        pending "$agent-cli" && install "$agent" "$(agent_name "$agent")"
      done
      pending skills && title "Linking shared skills" && fix_skills
      if pending web-deps && has npm; then
        install_web_packages
      fi
      if pending api-deps && has uv; then
        install_api_packages
      fi
      title "Checking .env files"
      create_env_files
      if has_agent claude && has claude && has node; then
        title "Checking Claude Code plugins"
        fix_claude_plugins
      fi
      if has_agent codex && has codex && has node; then
        title "Checking Codex plugins"
        fix_codex_plugins
      fi
      open_design_needs_connecting && connect_open_design
    else
      say "  Skipped. Nothing was installed."
      finish
      return
    fi
    # Again, now that it can see which folders the new tools went to.
    is command ok && install_command >/dev/null
    title "Checking again"
    run_all_checks
  elif [ -f web/.env.local ] && [ -f api/.env ]; then
    create_env_files
    run_checks project
  fi

  if [ "$INTERACTIVE" = 0 ]; then
    warn "Filling in .env files and signing in need a person at a terminal, so I skipped them."
  else
    is git todo && set_git_identity
    if is env-web todo || is env-api todo; then fill_env_files; fi
    is github todo && sign_in_github
    if has_agent codex && has codex && has node; then offer_to_remove_extra_plugins; fi
    [ "$OS" != linux ] && is open-design todo && get_open_design
    for agent in $AGENTS; do sign_in_agent "$agent"; done
  fi

  title "Final check"
  run_all_checks
  print_report
  finish
}

cmd_update() {
  local agent id label
  pick_saved_or_installed
  if [ -z "$AGENTS" ] || ! has node; then
    bad "Run dev setup first."
    return 1
  fi
  title "Checking for updates"
  run_checks project updates
  print_report update_rows
  if [ -z "$(blockers update_rows)" ]; then
    if grep -q "couldn't" "$TMP"/update-*; then
      title "Nothing to update, but some checks didn't work. Try again later."
      return 1
    fi
    title "${GREEN}You're on the latest versions. Nothing to update.${RESET}"
    return 0
  fi

  title "I'll update:"
  blockers update_rows | while IFS='|' read -r id label; do
    say "    $(printf '%-20s' "${label#*: }") $(detail "$id")"
  done
  note "This only changes your computer, not files the team shares."
  has_agent codex && is update-codex todo && note "Updating Codex can stop Codex tasks that are running in the background."
  if ! ask "Go ahead?"; then
    say "  Skipped. Nothing was updated."
    [ "$INTERACTIVE" = 1 ] || say "  To update without being asked: dev update --yes"
    return 1
  fi

  if is update-code todo; then
    title "Getting the newest main"
    if run git pull --ff-only origin main; then
      # This script may have changed too, so carry on with the new one.
      rm -rf "$TMP"
      exec "$BASH" "$ROOT/dev.sh" update --yes --agent "${AGENTS// /,}"
    fi
    bad "Your main couldn't be updated. The message above says why. I'll do the rest."
  fi
  if grep -qE '^(cask|formula) ' "$TMP"/update-*-source; then run brew update --quiet; fi
  is update-node todo && update_tool node Node.js
  is update-uv todo && update_tool uv uv
  is update-gh todo && update_tool gh "the GitHub CLI"
  for agent in $AGENTS; do is "update-$agent" todo && update_tool "$agent" "$(agent_name "$agent")"; done
  refresh_path
  pending web-deps && has npm && install_web_packages
  pending api-deps && has uv && install_api_packages
  has_agent claude && is update-claude-plugins todo && update_claude_plugins
  has_agent codex && is update-codex-plugins todo && title "Updating Codex plugins" && fix_codex_plugins

  title "Checking again"
  run_checks project updates
  print_report update_rows
  if [ -n "$(blockers update_rows)" ]; then
    title "Some updates didn't finish. The messages above say why."
    return 1
  fi
  title "${GREEN}You're up to date.${RESET}"
}

cmd_login() {
  local only=$1 agent
  if [ "$INTERACTIVE" = 0 ]; then
    bad "Signing in needs a person at a terminal."
    return 2
  fi
  pick_saved_or_installed
  if [ -z "$AGENTS" ] || ! has node; then
    bad "Run dev setup first."
    return 1
  fi
  if [ -n "$only" ]; then
    # shellcheck disable=SC2086
    if ! for agent in $AGENTS; do servers_for "$agent" http; done | grep -qxF "$only"; then
      bad "$only isn't a service you sign in to. Choose from: $(servers_for claude http | tr '\n' ' ')"
      return 2
    fi
    for agent in $AGENTS; do
      has "$(agent_bin "$agent")" && servers_for "$agent" http | grep -qxF "$only" && sign_in_server "$agent" "$only"
    done
    return 0
  fi
  title "Checking your sign-ins"
  # shellcheck disable=SC2086
  run_checks tools $AGENTS
  is github todo && sign_in_github
  for agent in $AGENTS; do sign_in_agent "$agent"; done
  # shellcheck disable=SC2086
  run_checks tools $AGENTS
  if [ -z "$(blockers | grep -E '^(github|claude|codex|cursor)[-|]' | grep -vE 'plugins|open-design')" ]; then
    title "${GREEN}You're signed in to everything.${RESET}"
    say "  To sign in to one service again: dev login supabase"
    return 0
  fi
  title "Still not connected"
  blockers | grep -E '^(github|claude|codex|cursor)[-|]' | while IFS='|' read -r _ agent; do bad "$agent"; done
  return 1
}

port_in_use() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

prefix() {
  local line
  while IFS= read -r line; do printf '%s%s%s %s\n' "$2" "$1" "$RESET" "$line"; done
}

# Stop a server and everything it started.
stop_group() {
  local winpid
  if [ "$OS" = windows ]; then
    for winpid in $(ps | awk -v group="$1" '$3 == group { print $4 }'); do
      taskkill.exe //F //T //PID "$winpid" >/dev/null 2>&1
    done
  fi
  kill -TERM -- "-$1" 2>/dev/null
}

cmd_start() {
  local api web
  run_checks project
  if is web-deps todo || is web-deps wait || is api-deps todo || is api-deps wait; then
    bad "Some packages are missing or out of date. Run dev setup first."
    return 1
  fi
  for port in 8000 3000; do
    if port_in_use "$port"; then
      bad "Something is already using port $port. Stop it, then try again."
      return 1
    fi
  done
  title "Starting Dialectic.ai"
  say "  Web  http://localhost:3000"
  say "  API  http://localhost:8000/docs"
  say "  Press Ctrl+C to stop both."
  say
  # Job control gives each server its own process group, so both can be stopped whole.
  set -m
  (cd api && exec uv run uvicorn app.main:app --reload --port 8000 2>&1 | prefix "[api]" "$CYAN") &
  api=$!
  (cd web && exec npm run dev -- --port 3000 2>&1 | prefix "[web]" "$GREEN") &
  web=$!
  set +m
  trap 'STOPPED=1' INT TERM
  STOPPED=0
  while [ "$STOPPED" = 0 ] && kill -0 "$api" 2>/dev/null && kill -0 "$web" 2>/dev/null; do sleep 1; done
  stop_group "$api"
  stop_group "$web"
  wait 2>/dev/null
  say
  if [ "$STOPPED" = 1 ]; then
    say "Stopped."
    return 0
  fi
  bad "One of the servers stopped by itself, so I stopped the other. The messages above say why."
  return 1
}

# job <name> <folder> <command...>: run in the background and record the result.
job() {
  local name=$1 dir=$2 start=$SECONDS
  shift 2
  if (cd "$dir" && "$@") >"$TMP/job-$name.log" 2>&1 </dev/null; then
    good "$name ${DIM}$((SECONDS - start))s${RESET}"
  else
    bad "$name"
    echo "$name" >>"$TMP/failed"
  fi
}

cmd_check() {
  local name
  run_checks project
  if ! is web-deps ok || ! is api-deps ok; then
    bad "Some packages are missing or out of date. Run dev setup first."
    return 1
  fi
  title "Running CI's checks"
  job web-lint web npm run lint &
  job web-format web npm run format:check &
  job web-tests web npm test &
  # Type generation and the build both write web/.next, so they take turns.
  {
    job web-types web npm run typecheck
    job web-build web npm run build
  } &
  job api-lint api uv run ruff check . &
  job api-format api uv run ruff format --check . &
  job api-tests api uv run pytest &
  job mcp-configs . uv run --no-project python scripts/sync-mcp.py --check &
  job ci-wiring . uv run scripts/check-ci-wiring.py &
  wait
  if [ ! -f "$TMP/failed" ]; then
    title "${GREEN}Everything passed.${RESET}"
    note "CI also applies the database migrations, which needs Docker and isn't run here."
    return 0
  fi
  while read -r name; do
    title "$name failed"
    tail -40 "$TMP/job-$name.log"
  done <"$TMP/failed"
  return 1
}

cmd_help() {
  cat <<EOF

${BOLD}dev${RESET}: set up and run Dialectic.ai

  ${BOLD}dev setup${RESET}            Check everything, install what's missing and sign you in
  ${BOLD}dev status${RESET}           Show what's ready and what isn't; changes nothing
  ${BOLD}dev update${RESET}           Update your tools, and match the repo's package and plugin versions
  ${BOLD}dev login${RESET}            Sign in to any service you're not connected to
  ${BOLD}dev login${RESET} <service>  Sign in to one service again, such as supabase
  ${BOLD}dev start${RESET}            Run the web app and the API together
  ${BOLD}dev check${RESET}            Run CI's web and API checks before you push
  ${BOLD}dev help${RESET}             Show this list

Options
  --agent claude,codex,cursor   Choose agents without the menu
  --change-agents               Show the agent menu again (setup only)
  --yes                         Say yes to installs without asking (setup and update)

No dev command yet? Use ./dev.sh in its place. On Windows, run it in Git Bash.
EOF
}

# ---------------------------------------------------------------- main

COMMAND=""
SERVICE=""
RECHOOSE=0
finished() {
  FINISHED=1
  exit "$1"
}
while [ $# -gt 0 ]; do
  case "$1" in
    --agent | --agents)
      AGENTS=${2:-}
      AGENTS=${AGENTS//,/ }
      [ -n "$AGENTS" ] || { bad "--agent needs a value: claude, codex or cursor" && finished 2; }
      for agent in $AGENTS; do
        case " $ALL_AGENTS " in *" $agent "*) ;; *) bad "Unknown agent: $agent. Use claude, codex or cursor." && finished 2 ;; esac
      done
      shift
      ;;
    --change-agents) RECHOOSE=1 ;;
    --yes | -y) ASSUME_YES=1 ;;
    -h | --help) COMMAND=help ;;
    -*) bad "Unknown option: $1" && cmd_help && finished 2 ;;
    *) if [ -z "$COMMAND" ]; then COMMAND=$1; else SERVICE=$1; fi ;;
  esac
  shift
done

ORIGINAL_PATH=$PATH
BREW_HOME=${HOMEBREW_PREFIX:-/opt/homebrew}
[ -d "$BREW_HOME" ] || BREW_HOME=/usr/local
case "${COMMAND:-help}" in
  help) ;;
  *) refresh_path ;;
esac
case "${COMMAND:-help}" in
  help) cmd_help ;;
  setup) cmd_setup ;;
  status) cmd_status ;;
  update) cmd_update ;;
  login) cmd_login "$SERVICE" ;;
  start) cmd_start ;;
  check) cmd_check ;;
  *) bad "Unknown command: $COMMAND" && cmd_help && (exit 2) ;;
esac
CODE=$?
FINISHED=1
[ "$COMMAND" = setup ] && make_dev_work_here
exit "$CODE"
