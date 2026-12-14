# `asmvel/inertia`

Build modern React, Vue, or Svelte single-page apps powered by your Asmvel backend — without writing a separate REST API. Implements the Inertia.js v1 & v2 protocol natively.

## Install

```bash
anvil package:add inertia
```

## Quick Start: Return an Inertia Page

One macro handles both first-load HTML pages (with `data-page="..."`) and client-side SPA transitions (`X-Inertia: true` JSON responses) automatically:

```asm
.include "asmvel.inc"

route "GET", "/dashboard", DashboardController_index, "dashboard"

controller_fn DashboardController_index
    inertia_lit "Dashboard", "{\"user\":\"Alice\",\"unread\":3}"
end_fn
```

## How It Responds Automatically

- **Browser visits `/dashboard`:** Returns a full HTML5 page containing `<div id="app" data-page='{"component":"Dashboard","props":{"user":"Alice","unread":3},...}'></div>`.
- **SPA clicks a link (`X-Inertia: true` header):** Returns pure JSON (`Content-Type: application/json`, `X-Inertia: true`, `Vary: X-Inertia`) for instant page swaps.
- **Asset version mismatch:** Automatically returns `409 Conflict` with `X-Inertia-Location` so browsers refresh stale JS bundles cleanly.

## Configuration (`.env`)

| Variable | Default | Description |
|---|---|---|
| `INERTIA_VERSION` | `1` | Asset hash for automatic client reloads |
| `INERTIA_ENTRY` | `/js/app.js` | Frontend bundle script URL |
