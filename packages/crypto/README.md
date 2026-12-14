# `asmvel/crypto`

Modern password hashing (**Argon2id** & **bcrypt**), hardware **AES-256-CBC + HMAC-SHA-256** encryption, SHA-256 / BLAKE2b hashing, and tamper-proof signed URLs.

## Install

```bash
anvil package:add crypto
```

## Quick Start: Generate Your App Key & Hash Passwords

First, generate an `APP_KEY` in `.env`:

```bash
anvil key:generate
```

Hash and verify passwords from your code or CLI:

```asm
.include "asmvel.inc"

action_fn hash_user_password
    # Hash password using Argon2id (configured by HASH_DRIVER)
    strlit rdi, rsi, "correct-horse-battery-staple"
    call av_hash_make                # rax = PHC hash ptr, rdx = len
end_fn
```

```bash
anvil hash:make "my-password"
anvil encrypt "secret payload"
anvil decrypt "<ciphertext>"
```

## Create a Signed Temporary URL

Generate tamper-proof links (used for email verification & password resets):

```asm
cstr rdi, "/verify/42"
mov rsi, 3600                        # expires in 1 hour (seconds)
call av_signed_url                   # rax = signed URL ptr, rdx = len
```

## Configuration (`.env`)

```env
APP_KEY=base64:...
HASH_DRIVER=argon2id    # argon2id | argon2i | bcrypt | pbkdf2
```
