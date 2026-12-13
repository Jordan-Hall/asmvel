# `asmvel/redis`

Zero-dependency pure-assembly **Redis RESP2** client over TCP supporting `AUTH`, `SELECT`, `GET`, `SET` (with `EX`/`NX`), `DEL`, `INCR`, `EXPIRE`, `LPUSH`, `RPOP`, `PING`, and pipelined commands for sessions, caching, rate limiting, and queues.

## Install

```bash
anvil package:add redis
```

## Configuration

```env
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_PASSWORD=
REDIS_DB=0
```

## Key Symbols

- `av_redis_get(key_p, key_l)` -> `(val_p, val_l)`
- `av_redis_set(key_p, key_l, val_p, val_l, ttl_sec)`
- `av_redis_del(key_p, key_l)` / `av_redis_incr(key_p, key_l, ttl_sec)`
- `av_redis_lpush(list_p, list_l, val_p, val_l)` / `av_redis_rpop(list_p, list_l)`
