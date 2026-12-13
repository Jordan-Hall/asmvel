# `asmvel/validation`

Declarative request validation engine with **37 built-in rules**, localized error messages (`lang/*.json`), JSON `422 Unprocessable Content` responses, web redirect-with-errors + old-input flashing, and custom rule registration.

## Install

```bash
anvil package:add validation
```

## Built-in Rules

`required`, `nullable`, `string`, `integer`, `numeric`, `boolean`, `email`, `url`, `alpha`, `alpha_num`, `alpha_dash`, `min`, `max`, `between`, `size`, `in`, `not_in`, `confirmed`, `same`, `different`, `unique`, `exists`, `regex`, `starts_with`, `ends_with`, `date`, `before`, `after`, `ip`, `ipv4`, `uuid`, `json`, `file`, `image`, `mimes`, `gt`, `lt`.

## Usage

```asm
cstr rdi, "email:required|email|unique:users,email;password:required|string|min:8|confirmed"
call av_validate
```
