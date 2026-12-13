---
name: asmvel-rpc
description: Build native JSON-RPC 2.0, Protobuf v3, HTTP/2 gRPC, and HTTP/3 QUIC endpoints in Asmvel (`packages/rpc`, `packages/http/http2.s`, `packages/tls/http3.s`).
---

# Asmvel RPC, gRPC & HTTP/3 Skill

## 1. JSON-RPC 2.0 (`rpc_method`)

```asm
.include "asmvel.inc"
rpc_method "posts.get", rpc_posts_get

action_fn rpc_posts_get
    # rdi = params JSON ptr, rsi = params JSON len
    call av_json_begin_obj
    cstr rdi, "ok"
    call av_json_key
    mov edi, 1
    call av_json_bool
    call av_json_end_obj
end_fn
```

Mount `route POST, "/rpc", av_rpc_dispatch, "rpc"` in `routes/api.s`.

## 2. Native HTTP/2 (`h2c`) gRPC + Protobuf v3 (`grpc_method`)

```asm
grpc_method "/myapp.MathService/Add", grpc_add

action_fn grpc_add, 32
    # rdi = req_pb, rsi = req_len, rdx = resp_buf, rcx = resp_cap
    # Use av_pb_next_field / av_pb_put_varint / av_pb_put_bytes
    # Return rax = encoded response length (or negative gRPC status code)
end_fn
```

Serve with `GRPC_PORT=50051 anvil serve:grpc`.

## 3. Native HTTP/2 (`h2`/`h2c`) & HTTP/3 (`QUICv1` + QPACK)

- `anvil serve` automatically speaks **HTTP/1.1** AND **HTTP/2 (`h2c` prior knowledge)** on the same TCP port.
- `anvil serve:tls` enforces **TLS 1.3 ONLY (RFC 8446)** with **Post-Quantum Hybrid `X25519MLKEM768`**, negotiates **ALPN `h2` / `http/1.1`**, and automatically co-hosts **RFC 9114 HTTP/3 over QUIC** on UDP `TLS_PORT` with `Alt-Svc: h3=":<port>"; ma=86400`.
