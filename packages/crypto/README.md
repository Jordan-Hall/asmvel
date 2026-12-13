# `asmvel/crypto`

Hardware-accelerated cryptography in pure assembly: SHA-256 (Intel SHA-NI with portable fallback), HMAC-SHA256, AES-256-CBC (AES-NI) authenticated encryption, Argon2id/i/d (RFC 9106), bcrypt (`$2y$`), PBKDF2-HMAC-SHA256, Base64/Base64url, and signed URLs.

## Install

```bash
anvil package:add crypto
```

## Key Capabilities

- **Password hashing (`HASH_DRIVER=argon2id|argon|bcrypt|pbkdf2`):** RFC 9106 verified Argon2id default (`m=65536, t=4, p=1`), OpenBSD-vector verified bcrypt, automatic transparent rehash (`av_hash_needs_rehash`).
- **Authenticated Encryption:** AES-256-CBC + HMAC-SHA256 using `APP_KEY` (`base64:...`), strict trailing-byte rejection, `anvil key:generate`, `anvil encrypt`, `anvil decrypt`.
- **Signed URLs:** `av_signed_url` and `av_verify_signed_url` with expiration checking and constant-time MAC verification (`av_memeq_ct`).
