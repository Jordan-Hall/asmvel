# `asmvel/http`

Build fast HTTP APIs and web routes with clean macros for routing, JSON input/output, middleware, file uploads, CORS, and Server-Sent Events.

## Install

```bash
anvil package:add http
```

## Quick Start: Build a JSON API Route

Create a controller and register routes in `app/Http/Controllers/UserController.s`:

```asm
.include "asmvel.inc"

# Register routes (GET, POST, PUT, PATCH, DELETE)
route "GET",  "/api/users/{id}", UserController_show,  "users.show"
route "POST", "/api/users",      UserController_store, "users.store"

# GET /api/users/42 -> {"id":"42","status":"active"}
controller_fn UserController_show
    param "id"                       # rax = ptr, rdx = len
    mov r12, rax
    mov r13, rdx

    respond_json
    json_obj
        json_field_str "id", r12, r13
        json_field_lit "status", "active"
    json_end
end_fn

# POST /api/users with {"name":"Alice"} -> 201 Created
controller_fn UserController_store
    json_input "name"                # reads JSON, form, or query field
    mov r12, rax
    mov r13, rdx

    respond_status 201
    respond_json
    json_obj
        json_field_str "created", r12, r13
    json_end
end_fn
```

Run your server and test it:

```bash
anvil serve
curl -X POST http://127.0.0.1:8000/api/users \
  -H "Content-Type: application/json" \
  -d '{"name":"Alice"}'
```

## Grouping Routes & Middleware

```asm
route_group "/api/v1", av_mw_api_throttle
    route "GET",    "/posts",      PostController_index,   "posts.index"
    route "POST",   "/posts",      PostController_store,   "posts.store"
    route "DELETE", "/posts/{id}", PostController_destroy, "posts.destroy"
end_group
```

## Returning Errors & Server-Sent Events

```asm
# Return 404 JSON (or RFC 9457 application/problem+json automatically)
problem_abort 404, "User not found"

# Stream live events to browsers
controller_fn StreamController_live
    sse_begin
    sse_event "ping", "{\"ok\":true}"
end_fn
```

## Configuration (`.env`)

| Variable | Default | Description |
|---|---|---|
| `APP_PORT` | `8000` | Port for HTTP/1.1 & HTTP/2 (`h2c`) |
| `WORKERS` | CPU cores | Number of prefork worker processes |
| `MAX_BODY_SIZE` | `67108864` | Max request body size in bytes (64 MiB) |
| `CORS_ALLOWED_ORIGINS` | *(off)* | Allowed origins, e.g. `https://app.example.com` or `*` |
