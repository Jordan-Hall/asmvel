# `asmvel/tls`

Native **TLS 1.3 (RFC 8446)** with Post-Quantum hybrid key exchange (`X25519MLKEM768`), **HTTP/2 (`h2` ALPN)**, **HTTP/3 + QPACK over QUICv1 (RFC 9000 / 9114 / 9204)**, and an outbound TLS 1.3 client for HTTPS, S3, AI APIs, and SMTPS/STARTTLS.

## Install

```bash
anvil package:add tls
```

Requires OpenSSL 3.5+ (`libssl`, `libcrypto`).

## Commands & Environment

- `anvil serve:tls` — Co-hosts HTTPS (TLS 1.3 + `h2` ALPN + HTTP/1.1) on TCP and HTTP/3 (QUICv1) on UDP with `Alt-Svc: h3` and HSTS preload.
- `anvil serve:h3` — Standalone HTTP/3 QUIC server.
- Env: `TLS_PORT` (`8443`), `TLS_CERT`, `TLS_KEY`, `TLS_ALPN`, `TLS_PQ_GROUPS` (`X25519MLKEM768:X25519`).

## Outbound TLS Client Symbols

- `av_tls_client_wrap(fd, sni_host, verify_peer)` -> `SSL*`
- `av_tls_write_all(ssl, buf, len)` / `av_tls_read(ssl, buf, len)` / `av_tls_close(ssl)`
