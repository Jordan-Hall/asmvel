# `asmvel/http`

Standards-compliant **HTTP/1.1 (RFC 9110 / 9112)** and **HTTP/2 (`h2c` & `h2`, RFC 9113 + RFC 7541 HPACK)** server with prefork + `epoll` workers, onion middleware, trie/param routing, content negotiation (`zstd`, `br`, `gzip`), RFC 9457 Problem Details, RFC 9530 `Repr-Digest`, RFC 8297 `103 Early Hints`, multipart uploads, CORS, SSE, and maintenance mode.

## Install

```bash
anvil package:add http
```

## Standards Supported

- **RFC 9110 / 9112:** Strict framing validation (smuggling rejection, CTL rejection, `Host` checks, `Expect: 100-continue`, conditional `ETag`/`If-Match`/`If-None-Match`/`If-Modified-Since`/`If-Range`, suffix & partial `Range`, `OPTIONS *`, `HEAD`).
- **RFC 9113 / 7541:** Full 61-entry static HPACK table + Huffman decoder + multiplexed HTTP/2 framing.
- **RFC 8878 / 7932 / 1952:** `Accept-Encoding` q-value negotiation choosing `zstd`, `br`, or `gzip` automatically.
- **RFC 9457 / 9530 / 8297:** Structured `application/problem+json`, SHA-256 `Repr-Digest`, and `103 Early Hints`.
