---
id: api-models-and-settings
name: API models and settings
paths:
  - "api/**"
---

Read AI models from settings (`CLAIM_MODEL`, `ANALYSIS_MODEL`). Flag a hardcoded provider or model name.

A new backend setting must be listed in `api/.env.example` and in `render.yaml` `envVars`. Secrets in `render.yaml` use `sync: false`. Flag a secret value committed in either file.
