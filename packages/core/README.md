# `asmvel/core`

Core assembly runtime and ergonomic DSL (`asmvel.inc`): per-request arena allocator, SIMD SSE2 string and JSON primitives, `.env` loader, multi-disk filesystem abstraction, TCP networking, and structured logging.

## Install

```bash
anvil package:add core
```

## Key Features

- **Per-request bump arena:** `av_alloc`, `av_dup`, `av_arena_reset` (zero GC pauses, `O(1)` reset between requests).
- **SIMD SSE2 strings:** `av_strlen`, `av_find`, `av_streq_ci`, `av_out_json_str` operating 16 bytes per iteration.
- **Ergonomic DSL (`asmvel.inc`):** `controller`, `action_fn`, `end_fn`, `route`, `json_begin`, `json_str`, `json_int`, `json_end`, `reply_json`, `req_param`, `req_json`, `req_input`, `problem_json`, `sse_begin`, `sse_event`.
- **Environment & Filesystem:** `.env` parser (`av_env`, `av_env_or`), multi-disk `av_storage_put/get/delete/exists`, and `av_log`.

## Example

```asm
.include "asmvel.inc"

route GET, "/ping", ping_ctrl

action_fn ping_ctrl
    json_begin
        json_str "status", "ok"
        json_int "uptime", 1
    json_end
end_fn
```
