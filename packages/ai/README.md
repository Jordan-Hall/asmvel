# `asmvel/ai`

**AI-First Diagnostics Core** built directly into every Asmvel application: secret-scrubbed diagnostic bundles (`anvil ai:diagnose`), native pure-assembly HTTPS/TLS 1.3 `--send` to OpenAI/Ollama/compatible LLM endpoints, localhost-gated live `/_ai/context` endpoint, and crash snapshots.

## Install

```bash
anvil package:add ai
```

## CLI & Endpoints

- `anvil ai:diagnose` — Print Markdown + JSON diagnostic bundle (all `KEY`, `SECRET`, `PASS`, `TOKEN`, `AUTH` env values automatically redacted to `[REDACTED]`).
- `anvil ai:diagnose --json` — Emit raw machine-readable JSON.
- `anvil ai:diagnose --out=diag.json` — Save bundle to file.
- `anvil ai:diagnose --send` — POST directly to `AI_API_URL` (`AI_API_KEY`, `AI_MODEL`) over native assembly HTTP/TLS 1.3.
- `GET /_ai/context` — Live JSON context strictly gated to `APP_DEBUG=true` AND `127.0.0.1`.
