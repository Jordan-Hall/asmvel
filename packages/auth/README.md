# `asmvel/auth`

Ready-to-use authentication and authorization: session login, "Remember Me" cookies, API Bearer tokens, Argon2id/bcrypt password hashing, and permission gates.

## Install

```bash
anvil package:add auth
```

## Quick Start: Protect Routes & Read the Logged-In User

Attach `av_mw_auth` (session login) or `av_mw_api_auth` (Bearer token) to any route group:

```asm
.include "asmvel.inc"

# Web routes (redirects guests to /login)
route_group "", av_mw_web, av_mw_auth
    route "GET", "/dashboard", DashboardController_index, "dashboard"
end_group

# API routes (returns 401 JSON if Bearer token is missing or invalid)
route_group "/api", av_mw_api_auth
    route "GET", "/me", ApiController_me, "api.me"
end_group

controller_fn ApiController_me
    call av_auth_id                  # rax = authenticated user ID
    mov r12, rax

    respond_json
    json_obj
        json_field_int "user_id", r12
        json_field_lit "authenticated", "true"
    json_end
end_fn
```

## Authorization Gates

Define who is allowed to edit a record:

```asm
gate "update-post", can_update_post

action_fn can_update_post
    # rdi = post owner_id -> return 1 if allowed, 0 if denied
    mov r12, rdi
    call av_auth_id
    cmp rax, r12
    sete al
    movzx eax, al
end_fn
```

## CLI Helpers

```bash
anvil hash:make "my-secret-password"          # hashes with Argon2id
anvil hash:check "my-secret-password" "$hash" # verifies Argon2id or bcrypt
anvil token:create 1 "cli-token"              # creates an API Bearer token
```
