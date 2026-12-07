---
id: mcp-config-source
name: MCP config source
paths:
  - ".ai/**"
---

MCP servers are defined only in `.ai/mcp.servers.json`. Flag a hand-edit of `.mcp.json`, `.cursor/mcp.json`, or the generated block in `.codex/config.toml`.

Flag a secret value in `.ai/mcp.servers.json`. List variable names in `env_vars` only.
