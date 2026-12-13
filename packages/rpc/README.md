# `asmvel/rpc`

Native **JSON-RPC 2.0**, **Protocol Buffers v3** wire codec (varint, zigzag, length-delimited fields), and **HTTP/2 (`h2c`) gRPC** server (`anvil serve:grpc`) written in pure x86-64 assembly.

## Install

```bash
anvil package:add rpc
```

## Features

- `rpc_method "<name>", <handler>` — Register JSON-RPC 2.0 endpoints automatically via ELF linker sections.
- `grpc_method "/pkg.Service/Method", <handler>` — Register HTTP/2 gRPC handlers with 5-byte length-prefixed Protobuf framing and `grpc-status` trailers.
- `av_pb_encode_*` / `av_pb_decode_*` — Zero-copy Protobuf v3 wire helpers.
