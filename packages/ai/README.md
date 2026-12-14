# `asmvel/ai`

Built-in AI diagnostics and crash triage. Automatically collects safe, secret-scrubbed crash reports, logs, routes, and system info — and optionally sends them straight to your AI provider (OpenAI, Anthropic, or local Ollama).

## Install

```bash
anvil package:add ai
```

## Quick Start: Diagnose Issues With One Command

```bash
# Print a human-readable diagnostic report (all secrets automatically scrubbed)
anvil ai:diagnose

# Output structured JSON (ready to paste into any coding agent)
anvil ai:diagnose --json

# Send directly to OpenAI, Anthropic, or Ollama for instant fix suggestions
anvil ai:diagnose --send
```

## Install Built-In AI Agent Skills

Give your AI coding assistant (Claude Code, Codex, Cursor, Antigravity) full knowledge of Asmvel's macros and conventions:

```bash
anvil skill:list
anvil skill:install .agents/skills
```

## Configuration (`.env`)

```env
AI_PROVIDER=openai                   # openai | anthropic | ollama
AI_MODEL=gpt-4o-mini
AI_API_KEY=sk-...
# AI_ENDPOINT=http://127.0.0.1:11434/v1/chat/completions
```

All sensitive keys (`APP_KEY`, `*_PASSWORD`, `*_SECRET`, `*_TOKEN`, `AI_API_KEY`) are stripped automatically before any diagnostic bundle is printed or sent.
