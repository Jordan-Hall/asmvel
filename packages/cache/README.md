# `asmvel/cache`

Key-value cache store and fixed-window rate limiter (`ThrottleRequests` middleware) backed by **SQLite/PostgreSQL/MySQL** or **Redis** (`CACHE_STORE=database|redis`).

## Install

```bash
anvil package:add cache
```

## Key Symbols & Commands

- `av_cache_get(key_p, key_l)` / `av_cache_put(key_p, key_l, val_p, val_l, ttl)` / `av_cache_forget(key_p, key_l)`
- `av_rate_limit_hit(key_p, key_l, max_attempts, decay_sec)` -> remaining attempts & `Retry-After`
- CLI: `anvil cache:clear`
