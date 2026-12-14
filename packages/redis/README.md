# `asmvel/redis`

Fast native Redis client speaking RESP2 over TCP — powers distributed caching (`CACHE_STORE=redis`), sessions (`SESSION_DRIVER=redis`), and background queues (`QUEUE_CONNECTION=redis`).

## Install

```bash
anvil package:add redis
```

## Quick Start: Get & Set Keys in Redis

```asm
.include "asmvel.inc"

action_fn update_online_banner
    # SET "site:banner" "Live now!" EX 300
    strlit rdi, rsi, "site:banner"
    strlit rdx, rcx, "Live now!"
    mov r8d, 300                     # expire after 300 seconds
    call av_redis_setex

    # GET "site:banner" -> rax = ptr (or 0 if missing), rdx = len
    strlit rdi, rsi, "site:banner"
    call av_redis_get
end_fn
```

## Configuration (`.env`)

```env
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_PASSWORD=

# Optional: switch cache, sessions, or queues to Redis with zero code changes:
CACHE_STORE=redis
SESSION_DRIVER=redis
QUEUE_CONNECTION=redis
```
