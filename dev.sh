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

NODE_MAJOR=24
NVM_VERSION=v0.42.0
ALL_AGENTS="claude codex cursor"
# Blank values that block setup. Any other blank value in .env.example is a warning.
REQUIRED_ENV=" NEXT_PUBLIC_SUPABASE_URL NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY NEXT_PUBLIC_API_URL DATABASE_URL SUPABASE_URL "
BLOCK_BEGIN="# >>> dialectic dev command >>>"
BLOCK_END="# <<< dialectic dev command <<<"

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
cd "$ROOT" || exit 1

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
  [ "$FINISHED" = 1 ] || printf '\n\nStopped. Run dev setup to pick up where you left off.\n'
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
  (
    trap 'kill "$nap" 2>/dev/null; exit' TERM
    sleep "$seconds" &
    nap=$!
    wait "$nap"
    kill "$pid" 2>/dev/null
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

node_major() { node -v 2>/dev/null | sed -n 's/^v\([0-9]*\)\..*/\1/p'; }

# Find tools that are installed but not on this shell's PATH yet, for example because
# the installer only changed the PATH of future terminals.
refresh_path() {
  if [ "$OS" = windows ]; then
    local registry
    registry=$(windows_powershell -NoProfile -Command \
      "[Environment]::GetEnvironmentVariable('Path','User') + ';' + [Environment]::GetEnvironmentVariable('Path','Machine')" \
      2>/dev/null </dev/null | tr -d '\r')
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
  major=$(node_major)
  if [ "${major:-0}" -lt "$NODE_MAJOR" ]; then
    for dir in "${NVM_DIR:-$HOME/.nvm}/versions/node/v$NODE_MAJOR".*/bin \
      "$BREW_HOME/opt/node@$NODE_MAJOR/bin"; do
      [ -x "$dir/node" ] && PATH="$dir:$PATH" && export PATH && hash -r && break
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

agent_name() {
  case "$1" in claude) echo "Claude Code" ;; codex) echo "Codex" ;; cursor) echo "Cursor" ;; esac
}
agent_bin() {
  case "$1" in
    claude | codex) echo "$1" ;;
    # Windows installs a .cmd launcher, which Git Bash only finds by its full name.
    cursor) if has cursor-agent; then echo cursor-agent; else echo cursor-agent.cmd; fi ;;
  esac
}
service_name() {
  case "$1" in
    supabase) echo "Supabase" ;; vercel) echo "Vercel" ;; render) echo "Render" ;;
    playwright) echo "Playwright" ;; *) echo "$1" ;;
  esac
}

# servers_for <agent> [http]: MCP servers this repo defines for the agent.
servers_for() {
  node -e '
    const [agent, type] = process.argv.slice(1);
    const { servers } = JSON.parse(require("fs").readFileSync(".ai/mcp.servers.json", "utf8"));
    for (const [name, s] of Object.entries(servers))
      if ((s.targets ?? [agent]).includes(agent) && (!type || s.type === type)) console.log(name);
  ' "$@" 2>/dev/null | tr -d '\r'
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
state() { if [ -f "$TMP/$1" ]; then sed -n '1s/|.*//p' "$TMP/$1"; else echo todo; fi; }
detail() { if [ -f "$TMP/$1" ]; then sed -n '1s/^[^|]*|//p' "$TMP/$1"; else echo "could not be checked"; fi; }
is() { [ "$(state "$1")" = "$2" ]; }
pending() { case "$(state "$1")" in todo | wait) return 0 ;; *) return 1 ;; esac; }

check_git() {
  local name email
  name=$(git config user.name)
  email=$(git config user.email)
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
  local major
  major=$(node_major)
  if [ -z "$major" ]; then
    put node todo "not installed"
  elif [ "$major" -lt "$NODE_MAJOR" ]; then
    put node todo "$(node -v) is too old; the project uses $NODE_MAJOR"
  elif [ "$major" -gt "$NODE_MAJOR" ]; then
    put node warn "$(node -v); the project uses $NODE_MAJOR, so results may differ from CI"
  else
    put node ok "$(node -v)"
  fi
}

check_uv() {
  if has uv; then put uv ok "$(uv --version 2>/dev/null | awk '{print $2}')"; else put uv todo "not installed"; fi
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

env_value() { sed -n "s/^$2=//p" "$1" 2>/dev/null | tail -1 | tr -d '\r"'"'" | sed 's/^ *//; s/ *$//'; }

# check_env <id> <file> <example>: reports the names of blank variables, never values.
check_env() {
  local key required="" optional=""
  if [ ! -f "$2" ]; then
    put "$1" todo "file is missing"
    return
  fi
  for key in $(sed -n 's/^\([A-Z][A-Z0-9_]*\)=.*/\1/p' "$3"); do
    [ -n "$(env_value "$2" "$key")" ] && continue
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

# Every agent check starts the same way: installed, then signed in.
check_agent_base() {
  local agent=$1 bin server
  bin=$(agent_bin "$agent")
  if ! has "$bin"; then
    put "$agent-cli" todo "not installed"
    put "$agent-account" wait "after it's installed"
    for server in $(servers_for "$agent"); do put "$agent-mcp-$server" wait "after it's installed"; done
    return 1
  fi
  put "$agent-cli" ok "$(limit 20 "$bin" --version 2>/dev/null | tr -d '\r' | head -1)"
}

check_claude() {
  local server
  put claude-plugins wait "after Claude Code is installed"
  check_agent_base claude || return
  if limit 30 claude auth status >/dev/null 2>&1; then
    put claude-account ok "signed in"
  else
    put claude-account todo "not signed in"
  fi
  if ! has node; then
    put claude-plugins wait "after Node.js is installed"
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
  claude_missing_plugins >"$TMP/claude-missing-plugins"
  if [ -s "$TMP/claude-missing-plugins" ]; then
    put claude-plugins todo "missing: $(tr '\n' ' ' <"$TMP/claude-missing-plugins")"
  else
    put claude-plugins ok "installed"
  fi
  wait
}

# Plugins the repo turns on in .claude/settings.json that this machine doesn't have.
claude_missing_plugins() {
  limit 30 claude plugin list --json >"$TMP/claude-plugins.json" 2>/dev/null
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
  ' <"$TMP/claude-plugins.json" | tr -d '\r'
}

check_codex() {
  local server status
  put codex-plugins wait "after Codex is installed"
  put codex-plugins-hook wait "after the plugins are installed"
  check_agent_base codex || return
  if limit 30 codex login status >/dev/null 2>&1; then
    put codex-account ok "signed in"
  else
    put codex-account todo "not signed in"
  fi
  if ! has node; then
    put codex-plugins wait "after Node.js is installed"
    return
  fi
  codex_plugins >"$TMP/codex-plugin-findings"
  if grep -q '^missing ' "$TMP/codex-plugin-findings"; then
    put codex-plugins todo "missing: $(codex_plugins_that missing | tr '\n' ' ')"
  elif grep -q '^extra ' "$TMP/codex-plugin-findings"; then
    put codex-plugins warn "installed, but you also have $(codex_plugins_that extra | tr '\n' ' ')"
  else
    put codex-plugins ok "installed"
  fi
  if grep -q '^hook ' "$TMP/codex-plugin-findings"; then
    put codex-plugins-hook todo "needs your approval"
  elif ! is codex-plugins todo; then
    put codex-plugins-hook ok "approved"
  fi
  limit 45 codex mcp list --json >"$TMP/codex.json" 2>/dev/null
  node -e '
    let list = [];
    try { list = JSON.parse(require("fs").readFileSync(0, "utf8")); } catch {}
    for (const s of list) console.log(s.name + " " + (s.enabled ? s.auth_status : "disabled"));
  ' <"$TMP/codex.json" | tr -d '\r' >"$TMP/codex-servers"
  for server in $(servers_for codex); do
    status=$(awk -v name="$server" '$1 == name { print $2 }' "$TMP/codex-servers")
    case "$status" in
      "") put "codex-mcp-$server" todo "Codex doesn't trust this folder yet" ;;
      not_logged_in) put "codex-mcp-$server" todo "needs sign-in" ;;
      disabled) put "codex-mcp-$server" todo "turned off in your Codex settings" ;;
      unsupported) put "codex-mcp-$server" ok "ready" ;;
      unknown) put "codex-mcp-$server" warn "Codex couldn't tell whether you're signed in" ;;
      *) put "codex-mcp-$server" ok "signed in" ;;
    esac
  done
}

# Compares this machine with .ai/codex-plugins.json. Prints one line per finding:
#   missing <plugin>   not installed, or not the version the team uses
#   extra <plugin>     another edition of a plugin the team uses, so its skills show up twice
#   hook <plugin>      installed, but Codex hasn't been told whether to run its hook
codex_plugins() {
  local kind plugin
  limit 45 codex plugin list --json >"$TMP/codex-plugins.json" 2>/dev/null
  node -e '
    const fs = require("fs");
    let have = [];
    try { have = JSON.parse(fs.readFileSync(0, "utf8")).installed ?? []; } catch {}
    have = have.filter((p) => p.enabled);
    const want = JSON.parse(fs.readFileSync(".ai/codex-plugins.json", "utf8"));
    for (const [id, { ref, hook }] of Object.entries(want)) {
      const found = have.some((p) => p.pluginId === id && "v" + p.version === ref);
      if (!found) console.log("missing " + id);
      else if (hook) console.log("hook " + id);
      const name = id.split("@")[0];
      for (const p of have) if (p.pluginId !== id && p.pluginId.startsWith(name)) console.log("extra " + p.pluginId);
    }
  ' <"$TMP/codex-plugins.json" | tr -d '\r' | while read -r kind plugin; do
    # Codex saves the approval in its own settings.
    [ "$kind" = hook ] && grep -qF "[hooks.state.\"$plugin:" "${CODEX_HOME:-$HOME/.codex}/config.toml" 2>/dev/null && continue
    echo "$kind $plugin"
  done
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
  local path slug dir
  path=$ROOT
  [ "$OS" = windows ] && path=$(cygpath -m "$ROOT")
  slug=$(printf '%s' "$path" | tr -cs 'A-Za-z0-9' '-' | sed 's/^-//; s/-$//' | tr '[:upper:]' '[:lower:]')
  for dir in "$HOME/.cursor/projects"/*/; do
    dir=${dir%/}
    [ "$(basename "$dir" | tr '[:upper:]' '[:lower:]')" = "$slug" ] && echo "$dir/mcps" && return
  done
}

check_cursor() {
  local server line editor dir plugin missing=""
  # The app and the terminal version share one plugin folder.
  has node && for plugin in $(node -e '
    const { plugins = {} } = JSON.parse(require("fs").readFileSync(".cursor/settings.json", "utf8"));
    for (const [name, p] of Object.entries(plugins)) if (p.enabled) console.log(name);
  ' | tr -d '\r'); do
    ls -d "$HOME/.cursor/plugins/cache"/*/"$plugin"/*/ >/dev/null 2>&1 || missing="$missing $plugin"
  done
  if ! has node; then
    put cursor-plugins wait "after Node.js is installed"
  elif [ -n "$missing" ]; then
    put cursor-plugins todo "not downloaded yet:$missing"
  else
    put cursor-plugins ok "installed"
  fi
  missing=""
  if check_agent_base cursor; then
    case "$(limit 30 "$(agent_bin cursor)" status 2>&1)" in
      *"Not logged in"*) put cursor-account todo "not signed in" ;;
      *"ogged in"*) put cursor-account ok "signed in" ;;
      *) put cursor-account todo "couldn't tell whether you're signed in" ;;
    esac
    if has node; then
      limit 60 "$(agent_bin cursor)" mcp list 2>/dev/null | tr -d '\r' >"$TMP/cursor-servers"
      for server in $(servers_for cursor); do
        line=$(sed -n "s/^$server: *//p" "$TMP/cursor-servers" | head -1)
        case "$line" in
          ready*) put "cursor-mcp-$server" ok "ready" ;;
          *approval*) put "cursor-mcp-$server" todo "needs your approval" ;;
          *authentication*) put "cursor-mcp-$server" todo "needs sign-in" ;;
          disabled*) put "cursor-mcp-$server" todo "turned off; needs your approval" ;;
          *) put "cursor-mcp-$server" todo "not connecting" ;;
        esac
      done
    fi
  fi
  if ! cursor_app_installed; then
    put cursor-editor ok "app not installed, nothing to do"
    return
  fi
  editor=$(cursor_editor_dir)
  for server in $(servers_for cursor); do
    dir=$(ls -d "$editor"/project-*-"$server" 2>/dev/null | head -1)
    if [ -z "$editor" ] || [ -z "$dir" ] || [ -f "$dir/STATUS.md" ]; then missing="$missing $(service_name "$server")"; fi
  done
  if [ -n "$missing" ]; then
    put cursor-editor todo "not connected in the app:$missing"
  else
    put cursor-editor ok "servers connected in the app"
  fi
}

check_command() {
  if [ -n "$(command_file)" ] && grep -qF "dialectic dev command" "$(command_file)" 2>/dev/null; then
    put command ok "installed"
  else
    put command warn "not installed; use ./dev.sh instead"
  fi
}

run_group() {
  case "$1" in
    tools)
      check_git &
      check_github &
      check_node &
      check_uv &
      ;;
    project)
      check_web_deps &
      check_api_deps &
      check_env env-web web/.env.local web/.env.example &
      check_env env-api api/.env api/.env.example &
      check_skills &
      check_command &
      ;;
    claude | codex | cursor) "check_$1" ;;
  esac
  wait
}

# run_checks <group>...: groups run side by side, with a spinner.
run_checks() {
  # shellcheck disable=SC1003
  local group pids="" pid i=0 frames='|/-\' alive
  for group in "$@"; do
    case "$group" in
      tools) rm -f "$TMP"/git "$TMP"/github "$TMP"/node "$TMP"/uv ;;
      project) rm -f "$TMP"/web-deps "$TMP"/api-deps "$TMP"/env-* "$TMP"/skills "$TMP"/command ;;
      *) rm -f "$TMP/$group"-* ;;
    esac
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
      sleep 0.2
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
  echo "Project"
  echo "web-deps|Web packages"
  echo "api-deps|API packages"
  echo "env-web|web/.env.local"
  echo "env-api|api/.env"
  echo "skills|Shared skills"
  echo "command|dev command"
  for agent in $AGENTS; do
    agent_name "$agent"
    echo "$agent-cli|Terminal version"
    echo "$agent-account|Account"
    for server in $(servers_for "$agent"); do echo "$agent-mcp-$server|$(service_name "$server") server"; done
    echo "$agent-plugins|Plugins"
    [ "$agent" = codex ] && echo "codex-plugins-hook|Plugin hook"
    [ "$agent" = cursor ] && echo "cursor-editor|Cursor app"
  done
  return 0
}

print_report() {
  local id label
  while IFS='|' read -r id label; do
    if [ -z "$label" ]; then
      title "$id"
      continue
    fi
    label=$(printf '%-20s' "$label")
    case "$(state "$id")" in
      ok) good "$label ${DIM}$(detail "$id")${RESET}" ;;
      warn) warn "$label $(detail "$id")" ;;
      wait) printf '  %s· %s %s%s\n' "$DIM" "$label" "$(detail "$id")" "$RESET" ;;
      *) bad "$label $(detail "$id")" ;;
    esac
  done <<EOF
$(rows)
EOF
}

# Everything that still blocks, as "id|label".
blockers() {
  local id label heading=""
  while IFS='|' read -r id label; do
    if [ -z "$label" ]; then heading=$id; else pending "$id" && echo "$id|$heading: $label"; fi
  done <<EOF
$(rows)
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

install_node() {
  local nvm="${NVM_DIR:-$HOME/.nvm}/nvm.sh"
  if [ "$OS" = windows ]; then
    winget_install "OpenJS.NodeJS.$NODE_MAJOR"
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
    winget_install astral-sh.uv
  elif has brew; then
    run brew install uv
  else
    run_installer https://astral.sh/uv/install.sh sh
  fi
}

install_gh() {
  if [ "$OS" = windows ]; then
    winget_install GitHub.cli
  elif has brew; then
    run brew install gh
  else
    say "  Install the GitHub CLI from https://cli.github.com, then run setup again."
    return 1
  fi
}

install_claude() {
  if [ "$OS" = windows ]; then
    winget_install Anthropic.ClaudeCode
  elif has brew; then
    run brew install --cask claude-code
  else
    run_installer https://claude.ai/install.sh bash
  fi
}

install_codex() {
  if [ "$OS" = windows ]; then
    winget_install OpenAI.Codex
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

fix_claude_plugins() {
  local plugin repo
  claude_missing_plugins >"$TMP/claude-missing-plugins"
  while read -r plugin; do
    repo=$(node -e '
      const s = JSON.parse(require("fs").readFileSync(".claude/settings.json", "utf8"));
      console.log(s.extraKnownMarketplaces?.[process.argv[1]]?.source?.repo ?? "");
    ' "${plugin#*@}" | tr -d '\r')
    [ -n "$repo" ] && run claude plugin marketplace add "$repo" </dev/null
    # Local scope keeps the change out of the committed .claude/settings.json.
    if run claude plugin install "$plugin" --scope local </dev/null; then good "$plugin installed"; else bad "$plugin didn't install"; fi
  done <"$TMP/claude-missing-plugins"
}

# Fill a blank value, or add the variable if the file doesn't have it.
env_fill() {
  [ -n "$(env_value "$1" "$2")" ] && return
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

command_file() {
  if [ "$OS" = windows ]; then
    [ -n "${LOCALAPPDATA:-}" ] && echo "$(cygpath -u "$LOCALAPPDATA")/Microsoft/WindowsApps/dev.cmd"
    return
  fi
  case "${SHELL:-}" in
    */zsh) echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    */bash) if [ "$OS" = mac ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi ;;
  esac
}

# shell_block <profile>
shell_block() {
  local dir old new_path=$ORIGINAL_PATH
  old=$(sed -n "/^$BLOCK_BEGIN\$/,/^$BLOCK_END\$/p" "$1")
  echo "$BLOCK_BEGIN"
  # Folders with tools this setup uses that a new terminal wouldn't find by itself. Once
  # the block has such a line, this terminal's PATH has the folder too, so keep the line.
  for dir in "$HOME/.local/bin" "$BREW_HOME/bin" "$BREW_HOME/opt/node@$NODE_MAJOR/bin"; do
    if ! printf '%s\n' "$old" | grep -qF "export PATH=\"$dir:"; then
      [ -d "$dir" ] || continue
      case ":$new_path:" in *":$dir:"*) continue ;; esac
      # Leave the Node a new terminal finds alone if it is new enough.
      case "$dir" in *node@*) [ "$(PATH=$new_path node_major || echo 0)" -ge "$NODE_MAJOR" ] 2>/dev/null && continue ;; esac
    fi
    echo "export PATH=\"$dir:\$PATH\""
    new_path="$dir:$new_path"
  done
  cat <<'EOF'
function dev {
  local dir="$PWD"
  while [ -n "$dir" ]; do
    if [ -f "$dir/dev.sh" ] && [ -f "$dir/.ai/mcp.servers.json" ]; then
      bash "$dir/dev.sh" "$@"
      return
    fi
    dir="${dir%/*}"
  done
  echo "dev: run this inside the Dialectic.ai repo" >&2
  return 1
}
EOF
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
  local file
  file=$(command_file)
  if [ -z "$file" ]; then
    warn "I don't know how to add a command to this shell. Use ./dev.sh instead of dev."
    return
  fi
  if [ "$OS" = windows ]; then
    if [ -e "$file" ] && ! grep -q "dialectic dev command" "$file"; then
      warn "You already have a different dev command at $file. Use ./dev.sh instead."
      return
    fi
    mkdir -p "$(dirname "$file")" && write_windows_command "$file" && good "dev works in PowerShell and Command Prompt"
    write_shell_block "$HOME/.bashrc" && good "dev works in Git Bash"
  else
    write_shell_block "$file" && good "Added dev to $file"
  fi
  NEW_COMMAND=1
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
  if [ -z "$(blockers | grep "^$agent-" | grep -vE '^(claude|codex)-plugins\|')" ]; then return; fi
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
  pick_saved_or_installed
  [ "$INTERACTIVE" = 1 ] || say "Checking your setup..."
  run_all_checks
  print_report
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
    if ask "Add a dev command, so you can type dev instead of ./dev.sh?"; then install_command; fi
    check_command
  fi

  if [ -z "$(blockers)" ]; then
    title "${GREEN}You're already set up. Nothing to do.${RESET}"
    say "  Run dev start to open the app, or dev help to see everything."
    [ "${NEW_COMMAND:-0}" = 1 ] && say "  Open a new terminal to use the dev command."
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
        title "Installing web packages"
        if (cd web && run npm ci); then good "Web packages installed"; else bad "npm ci failed"; fi
      fi
      if pending api-deps && has uv; then
        title "Installing API packages"
        if (cd api && run uv sync --locked); then good "API packages installed"; else bad "uv sync failed"; fi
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
    for agent in $AGENTS; do sign_in_agent "$agent"; done
  fi

  title "Final check"
  run_all_checks
  print_report
  [ "${NEW_COMMAND:-0}" = 1 ] && say && say "  Open a new terminal to use the dev command."
  finish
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
  if [ -z "$(blockers | grep -E '^(github|claude|codex|cursor)[-|]' | grep -v plugins)" ]; then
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
  ${BOLD}dev login${RESET}            Sign in to any service you're not connected to
  ${BOLD}dev login${RESET} <service>  Sign in to one service again, such as supabase
  ${BOLD}dev start${RESET}            Run the web app and the API together
  ${BOLD}dev check${RESET}            Run CI's web and API checks before you push
  ${BOLD}dev help${RESET}             Show this list

Options
  --agent claude,codex,cursor   Choose agents without the menu
  --change-agents               Show the agent menu again (setup only)
  --yes                         Say yes to installs without asking (setup only)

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
      AGENTS=$(printf '%s' "${2:-}" | tr ',' ' ')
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
  login) cmd_login "$SERVICE" ;;
  start) cmd_start ;;
  check) cmd_check ;;
  *) bad "Unknown command: $COMMAND" && cmd_help && (exit 2) ;;
esac
CODE=$?
FINISHED=1
exit "$CODE"
