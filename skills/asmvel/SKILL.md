---
name: asmvel
description: Build high-performance web applications, APIs, and services with Asmvel — a 100% pure-assembly web framework with expressive DSL macros, native HTTP/1.1 + HTTP/2 + HTTP/3 (QUIC), TLS 1.3 Post-Quantum, Asmvel ORM, AOT views, and the native `anvil` CLI.
---

# Asmvel Framework Skill

Use this skill whenever creating, editing, building, or running an Asmvel application.

## Core Architecture & CLI (`anvil`)

Asmvel applications are assembled directly into tiny native binaries (~90–190 KiB) using the native `anvil` CLI:

```sh
anvil build                     # incremental assemble + dead-stripped link (--gc-sections -s)
anvil serve                     # prefork + epoll HTTP/1.1 & HTTP/2 (h2c) server
anvil serve:tls                 # native OpenSSL 3.5 TLS 1.3 (X25519MLKEM768) + HTTP/2 (h2) + co-hosted HTTP/3 (QUIC)
anvil serve:h3                  # standalone HTTP/3 over QUIC (RFC 9114 + QPACK RFC 9204)
anvil migrate --seed            # run migrations and seeders
anvil view:cache                # AOT-compile templates into x86-64 machine code (native)
anvil doc [package]             # generate or view README + ### self-documented API docs
anvil route:list                # inspect registered routes and middleware
anvil ai:diagnose [--json|--send] # collect/send scrubbed AI diagnostic bundle (native TLS 1.3)
anvil make:controller Admin/UserController  # nested folder scaffolding supported on all make:* generators
anvil package:list | package:add <name> | package:sync | package:install <git-url>
anvil target:list               # list cross-platform PAL & embedded targets
anvil test                      # run end-to-end test suite
```

## Ergonomic Assembly DSL (`packages/core/asmvel.inc`)

ALWAYS include `.include "asmvel.inc"` at the top of every `.s` file. Prefer the high-level ABI-safe macros over raw prologue/epilogue boilerplate:

```asm
.include "asmvel.inc"

# Nested route groups (up to 6 levels deep)
route_group "/api"
    route_group "/v1"
        route "GET",  "/posts",      PostController_index, "posts.index"
        route "POST", "/posts",      PostController_store, "posts.store"
        route "GET",  "/posts/{id}", PostController_show,  "posts.show"
    end_group
end_group

# Asmvel ORM model with batched IN (...) eager loading
model Post, "posts", fillable="title,body", soft_deletes=1, per_page=25
belongs_to Post, "author", User, "user_id"

# Controller action (automatic 16-byte SysV stack alignment, rbx/r12-r15 saved)
controller_fn PostController_index
    respond_json
    query           Post
    mov             rbx, rax
    q_with          rbx, "author"
    q_latest        rbx
    q_paginate_json rbx, 25
end_fn
```

## Critical x86-64 ABI Rules (Avoid Crashes!)

1. **SysV 16-byte Stack Alignment**: Every `call` instruction (especially into `libssl`, `libsqlite3`, `libz`, `libc`) MUST execute with `rsp % 16 == 0`. Use `controller_fn Name, locals` / `fn_begin Name, locals` and `end_fn` — they compute exact 16-byte alignment automatically.
2. **Caller- vs Callee-Saved Registers**: `rbx, rbp, r12, r13, r14, r15` are callee-saved; `rax, rcx, rdx, rsi, rdi, r8–r11` are clobbered by calls.
3. **Numeric Local Labels**: Never start a GNU `as` local label with a leading zero (`01:` fails as octal); use `1:`, `10:`, `11:`, or `.Lname:`.
4. **Modern Standards Built In**:
   - Compression negotiates `zstd` (RFC 8878) -> `br` (RFC 7932) -> `gzip` (RFC 1952) automatically via `Accept-Encoding` q-values.
   - `Accept: application/problem+json` automatically emits RFC 9457 Problem Details on `av_abort` / `av_abort_msg`.
   - `Want-Repr-Digest: sha-256=...` automatically computes hardware SHA-NI RFC 9530 `Repr-Digest`.
   - `call av_early_hints` flushes RFC 8297 `103 Early Hints`.
