# `asmvel/cache`

Store and retrieve cached values with expiration times (TTL), plus built-in API rate limiting (`ThrottleRequests`) backed by your database or Redis.

## Install

```bash
anvil package:add cache
```

## Quick Start: Cache Expensive Data

```asm
.include "asmvel.inc"

controller_fn StatsController_index
    # Try reading from cache first
    strlit rdi, rsi, "homepage:stats"
    call av_cache_get                # rax = value_ptr (or 0 if miss), rdx = len
    test rax, rax
    jnz .Lhit

    # Cache miss: compute and store for 60 seconds
    strlit rdi, rsi, "homepage:stats"
    strlit rdx, rcx, "{\"users\":1024}"
    mov r8d, 60                      # TTL in seconds
    call av_cache_put

    strlit rax, rdx, "{\"users\":1024}"
.Lhit:
    mov rdi, rax
    mov rsi, rdx
    respond_json
    call av_out
end_fn
```

## Rate-Limiting Routes

Add `av_mw_api_throttle` to any route group (returns `429 Too Many Requests` + `Retry-After` automatically):

```asm
route_group "/api", av_mw_api_throttle
    route "GET", "/search", SearchController_index, "api.search"
end_group
```

## Configuration (`.env`) & CLI

```env
CACHE_STORE=database    # or "redis"
```

```bash
anvil cache:clear
```
