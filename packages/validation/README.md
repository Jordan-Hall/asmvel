# `asmvel/validation`

Validate incoming JSON, form, and multipart requests with familiar pipe-separated rules like `required|email|max:255` and automatic `422` JSON or session flash errors.

## Install

```bash
anvil package:add validation
```

## Quick Start: Validate a Request

Call `validate` at the top of any controller — if validation fails, Asmvel automatically returns `422 Unprocessable Entity` (for JSON APIs) or redirects back with errors (for web forms):

```asm
.include "asmvel.inc"

controller_fn RegisterController_store
    validate "name:required|string|max:100;email:required|email|unique:users,email;password:required|min:8|confirmed"
    test eax, eax
    jz .Ldone                        # error response already sent!

    # Input is valid — read fields safely
    json_input "email"
    # ... create user ...
.Ldone:
end_fn
```

## Supported Rules

| Rule | Example | Meaning |
|---|---|---|
| `required` | `title:required` | Field must be present and non-empty |
| `nullable` | `bio:nullable\|max:500` | Allows empty/missing values |
| `string` / `integer` / `numeric` / `boolean` | `age:integer\|min:18` | Type check |
| `email` / `url` | `email:required\|email` | Valid email address or HTTP(S) URL |
| `min:N` / `max:N` | `password:min:8\|max:72` | Min/max string length or numeric value |
| `in:a,b,c` | `role:in:user,editor,admin` | Value must match whitelist |
| `confirmed` | `password:confirmed` | Must match `password_confirmation` |
| `unique:table,col` / `exists:table,col` | `email:unique:users,email` | Checks live database |
| `image` | `avatar:image\|max:1024` | Verifies real PNG/JPEG/GIF/WebP magic bytes |
