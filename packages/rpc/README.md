# `asmvel/rpc`

Expose **JSON-RPC 2.0** endpoints and **HTTP/2 gRPC** services with built-in Protocol Buffers v3 encoding — no external `protoc` code generator required.

## Install

```bash
anvil package:add rpc
```

## Quick Start: Add a JSON-RPC 2.0 Method

```asm
.include "asmvel.inc"

# Mount the JSON-RPC endpoint and register methods
route "POST", "/rpc", av_rpc_dispatch, "rpc"
rpc_method "app.ping", Rpc_ping

action_fn Rpc_ping
    json_obj
        json_field_lit "pong", "ok"
    json_end
end_fn
```

Call it with `curl`:

```bash
curl -X POST http://127.0.0.1:8000/rpc \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","method":"app.ping","id":1}'
# -> {"jsonrpc":"2.0","result":{"pong":"ok"},"id":1}
```

## Quick Start: Add an HTTP/2 gRPC Service

```asm
grpc_method "/catalog.Catalog/Ping", Grpc_ping

action_fn Grpc_ping
    # rdi = request protobuf bytes, rsi = req_len
    # rdx = response buffer, rcx = response capacity -> return bytes written in rax
    mov r12, rdx
    mov rdi, r12
    mov esi, 1                       # protobuf field #1 (string)
    strlit rdx, rcx, "ok"
    call av_pb_write_string          # rax = encoded length
end_fn
```

Start the gRPC HTTP/2 server:

```bash
anvil serve:grpc
```
