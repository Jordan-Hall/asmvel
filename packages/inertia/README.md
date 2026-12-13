# `asmvel/inertia`

Full **Inertia.js v1/v2** server protocol in pure assembly: initial HTML5 `data-page` shell, `X-Inertia: true` XHR JSON responses, `Vary: X-Inertia`, `409 Conflict` + `X-Inertia-Location` asset version reloads, `302 -> 303 See Other` redirects for `PUT`/`PATCH`/`DELETE`, and `X-Inertia-Partial-Data` partial prop filtering.

## Install

```bash
anvil package:add inertia
```

## Key Symbols

- `av_inertia_version(ver_cstr)` — Configure current frontend asset version hash.
- `av_inertia_render(component_cstr, props_json_p, props_json_l)` — Automatically negotiates HTML shell vs JSON XHR page object and filters partial reload props.
- `av_inertia_redirect(url_cstr)` — Emits `303 See Other` on `PUT`/`PATCH`/`DELETE` per Inertia spec.
