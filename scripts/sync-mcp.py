#!/usr/bin/env python3
"""Generate every tool's MCP config from one source file.

Source:   .ai/mcp.servers.json   (the ONLY file you edit)
Outputs:  .mcp.json              Claude Code
          .cursor/mcp.json       Cursor
          .codex/config.toml     Codex (only the generated block between markers)

Usage:
    python scripts/sync-mcp.py           # write the outputs
    python scripts/sync-mcp.py --check   # exit 1 if outputs are out of date (for CI)

Server fields in the source file:
    type       "stdio" or "http"
    command    stdio only
    args       stdio only
    url        http only
    oauth_client_ids
               http only, optional; {target: client_id} for servers whose OAuth needs a
               pre-registered public client ID per tool instead of dynamic registration
    env_vars   stdio only, optional; env var NAMES to pass through (never put values here)
    wrap       optional; true = run the command through a tiny Node launcher so the same
               committed config works on native Windows (where `npx` needs a shell) and Mac
    targets    optional subset of ["claude", "cursor", "codex"]; default is all three
"""
import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / ".ai" / "mcp.servers.json"
CLAUDE_OUT = ROOT / ".mcp.json"
CURSOR_OUT = ROOT / ".cursor" / "mcp.json"
CODEX_OUT = ROOT / ".codex" / "config.toml"

BEGIN = "# >>> BEGIN generated MCP servers (scripts/sync-mcp.py). Do not edit by hand. >>>"
END = "# <<< END generated MCP servers <<<"

# Runs `<command> <args...>` and works for npx/.cmd shims on Windows (shell is needed
# there) as well as Mac/Linux. process.argv = [node, command, ...args] after the `--`.
LAUNCHER = (
    "const{spawn}=require('child_process');"
    "const c=spawn(process.argv[1],process.argv.slice(2),"
    "{stdio:'inherit',shell:process.platform==='win32'});"
    "c.on('error',e=>{console.error(e.message);process.exit(1)});"
    "c.on('exit',code=>process.exit(code===null?1:code));"
    "for(const s of['SIGINT','SIGTERM'])process.on(s,()=>c.kill());"
)

ALL_TARGETS = ["claude", "cursor", "codex"]


def load_servers():
    data = json.loads(SOURCE.read_text(encoding="utf-8"))
    servers = data["servers"]
    for name, s in servers.items():
        if s.get("type") not in ("stdio", "http"):
            sys.exit(f"{name}: type must be 'stdio' or 'http'")
        if s["type"] == "stdio" and "command" not in s:
            sys.exit(f"{name}: stdio server needs 'command'")
        if s["type"] == "http" and "url" not in s:
            sys.exit(f"{name}: http server needs 'url'")
        if s["type"] == "http" and "env_vars" in s:
            sys.exit(f"{name}: env_vars is only for stdio servers")
        for t in s.get("targets", ALL_TARGETS):
            if t not in ALL_TARGETS:
                sys.exit(f"{name}: unknown target '{t}'")
        if "oauth_client_ids" in s:
            if s["type"] != "http":
                sys.exit(f"{name}: oauth_client_ids is only for http servers")
            for t in s["oauth_client_ids"]:
                if t not in ALL_TARGETS:
                    sys.exit(f"{name}: unknown target '{t}' in oauth_client_ids")
    return servers


def oauth_client_id(s, target):
    return s.get("oauth_client_ids", {}).get(target)


def command_and_args(s):
    if s.get("wrap"):
        return "node", ["-e", LAUNCHER, "--", s["command"], *s.get("args", [])]
    return s["command"], list(s.get("args", []))


def claude_entry(s):
    if s["type"] == "http":
        entry = {"type": "http", "url": s["url"]}
        if client_id := oauth_client_id(s, "claude"):
            entry["oauth"] = {"clientId": client_id}
        return entry
    cmd, args = command_and_args(s)
    entry = {"type": "stdio", "command": cmd, "args": args}
    if s.get("env_vars"):
        entry["env"] = {v: "${%s}" % v for v in s["env_vars"]}
    return entry


def cursor_entry(s):
    if s["type"] == "http":
        entry = {"url": s["url"]}
        if client_id := oauth_client_id(s, "cursor"):
            entry["auth"] = {"CLIENT_ID": client_id}
        return entry
    cmd, args = command_and_args(s)
    entry = {"command": cmd, "args": args}
    if s.get("env_vars"):
        entry["env"] = {v: "${env:%s}" % v for v in s["env_vars"]}
    return entry


def render_json(servers, target, make_entry):
    out = {
        "mcpServers": {
            name: make_entry(s)
            for name, s in servers.items()
            if target in s.get("targets", ALL_TARGETS)
        }
    }
    return json.dumps(out, indent=2) + "\n"


def toml_str(v):
    return json.dumps(v, ensure_ascii=False)


def render_codex_block(servers):
    lines = [BEGIN]
    for name, s in servers.items():
        if "codex" not in s.get("targets", ALL_TARGETS):
            continue
        lines.append("")
        lines.append(f"[mcp_servers.{name}]")
        if s["type"] == "http":
            lines.append(f"url = {toml_str(s['url'])}")
            if client_id := oauth_client_id(s, "codex"):
                lines.append(f"[mcp_servers.{name}.oauth]")
                lines.append(f"client_id = {toml_str(client_id)}")
        else:
            cmd, args = command_and_args(s)
            lines.append(f"command = {toml_str(cmd)}")
            lines.append("args = [" + ", ".join(toml_str(a) for a in args) + "]")
            if s.get("env_vars"):
                lines.append("env_vars = [" + ", ".join(toml_str(v) for v in s["env_vars"]) + "]")
    lines.append(END)
    return "\n".join(lines) + "\n"


def merge_codex(existing, block):
    """Replace the generated block in place, or append it if there isn't one yet."""
    if BEGIN in existing and END in existing:
        start = existing.index(BEGIN)
        end = existing.index(END) + len(END)
        tail = existing[end:].lstrip("\n")
        head = existing[:start]
        return head + block + ("\n" + tail if tail else "")
    if existing and not existing.endswith("\n"):
        existing += "\n"
    return existing + ("\n" if existing else "") + block


def read(path):
    # Text mode normalizes CRLF to LF, so Windows checkouts compare equal.
    return path.read_text(encoding="utf-8") if path.exists() else ""


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="fail if generated files are out of date")
    args = ap.parse_args()

    servers = load_servers()
    codex_new = merge_codex(read(CODEX_OUT), render_codex_block(servers))
    outputs = {
        CLAUDE_OUT: render_json(servers, "claude", claude_entry),
        CURSOR_OUT: render_json(servers, "cursor", cursor_entry),
        CODEX_OUT: codex_new,
    }

    stale = [p for p, text in outputs.items() if read(p) != text]
    if args.check:
        if stale:
            print("Out of date (run `python scripts/sync-mcp.py` and commit):")
            for p in stale:
                print(f"  {p.relative_to(ROOT)}")
            sys.exit(1)
        print("MCP configs are in sync.")
        return

    for p in stale:
        write(p, outputs[p])
        print(f"wrote {p.relative_to(ROOT)}")
    if not stale:
        print("Nothing to change.")


if __name__ == "__main__":
    main()
