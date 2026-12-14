# `asmvel/core`

The foundation of every Asmvel app: readable DSL macros (`asmvel.inc`), automatic per-request memory management, `.env` loading, fast string helpers, and JSON building.

## Install

Included automatically in every Asmvel project:

```bash
anvil package:add core
```

## Quick Start: Write Clean, Readable Assembly

You don't need to manage raw stack frames or `malloc`/`free`. Include `asmvel.inc` and use `action_fn` / `end_fn`:

```asm
.include "asmvel.inc"

action_fn greet_user
    # Read an environment variable with a default fallback
    cstr rdi, "APP_NAME"
    cstr rsi, "MyApp"
    call av_env_or                   # rax = C string pointer

    # Build a dynamic string safely (auto-freed after request)
    mov r12, rax
    call av_sb_reset
    cstr rdi, "Welcome to "
    call av_sb_cstr
    mov rdi, r12
    call av_sb_cstr
    call av_sb_finish                # rax = ptr, rdx = len
end_fn
```

## Everyday Helpers

| Task | How to write it |
|---|---|
| Define a controller function | `controller_fn MyController_index` ... `end_fn` |
| Define a helper function | `action_fn my_helper` ... `end_fn` |
| Read `.env` variable | `cstr rdi, "APP_URL"` -> `call av_env` |
| Allocate request-scoped memory | `mov rdi, 256` -> `call av_alloc` (auto-freed!) |
| Compare strings safely | `if_streq r12, r13, "admin", .Lis_admin` |
| Build JSON without escaping bugs | `json_obj` / `json_field_lit` / `json_field_str` / `json_end` |

## Why Per-Request Memory Is Effortless

Every HTTP request gets a fast bump arena. Any memory allocated with `av_alloc` or `av_sb_*` during a request is reclaimed automatically in one instruction when the response finishes — zero memory leaks and zero GC pauses.
