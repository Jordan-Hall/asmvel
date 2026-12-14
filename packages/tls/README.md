# `asmvel/tls`

Serve HTTPS with **TLS 1.3**, **Post-Quantum encryption (`X25519MLKEM768`)**, **HTTP/2**, and **HTTP/3 over QUIC** out of the box — no Nginx, Caddy, or reverse proxy required.

## Install

```bash
anvil package:add tls
```

## Quick Start: Run HTTPS + HTTP/2 + HTTP/3 Locally

1. Generate a local development certificate (or point `.env` at your Let's Encrypt cert):

```bash
mkdir -p storage/tls
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
  -keyout storage/tls/key.pem -out storage/tls/cert.pem \
  -days 365 -nodes -subj "/CN=localhost"
```

2. Add to `.env`:

```env
TLS_PORT=8443
TLS_CERT=storage/tls/cert.pem
TLS_KEY=storage/tls/key.pem
```

3. Start the server (serves **HTTPS HTTP/1.1 + HTTP/2 + HTTP/3 QUIC** on port `8443` simultaneously):

```bash
anvil serve:tls
```

4. Test HTTP/2 and HTTP/3 with `curl`:

```bash
curl -k --http2 https://127.0.0.1:8443/api/health
curl -k --http3-only https://127.0.0.1:8443/api/health
```

## Outbound HTTPS Requests

Packages like `storage` (S3), `mail` (SMTP TLS), and `ai` (`--send`) automatically use `av_tls_client_wrap(fd, host, verify)` to open verified TLS 1.3 connections.
