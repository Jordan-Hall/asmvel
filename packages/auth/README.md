# `asmvel/auth`

Full authentication and authorization stack: DB/Redis sessions with session-fixation regeneration, CSRF tokens (cookie + form + `X-CSRF-TOKEN` header), login/logout, remember-me encrypted cookies, hashed bearer API tokens, password reset, signed email verification, and gate/policy checks (`av_gate_define`, `av_gate_allows`, `av_authorize`).

## Install

```bash
anvil package:add auth
```

## Middleware

- `web` — Sessions, CSRF verification, remember-me hydration, flash/old input.
- `auth` / `guest` / `verified` — Route protection for web flows.
- `auth:api` — Constant-time SHA-256 bearer token authentication for JSON APIs.
