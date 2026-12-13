# Asmvel

A Laravel-shaped web framework written in x86-64 assembly (GNU as, Intel syntax, Linux).
SQLite is the only library it links. TLS is handled by a small Go reverse proxy.

```
framework/   ~8k lines of assembly: HTTP server, router, middleware, views, ORM,
             migrations, sessions, CSRF, auth, API tokens, queue, scheduler, crypto
app/         your controllers, middleware, models, jobs, scheduled tasks (assembly)
routes/      web.s and api.s, written with route macros
resources/   Blade-style templates
database/    SQL migrations with "-- @down" sections, plus a seeder
tls/         Go TLS terminator (HTTPS, HTTP/2, HSTS, HTTP→HTTPS redirect)
artisan      Python dev CLI: build, serve, make:*, test
```

## Quick start

Requirements: Linux x86-64, `as`, `gcc` (used only to link), `make`, `libsqlite3.so.0`, Python 3.
The TLS proxy also needs Go, or the toolchain in `.toolchain/`.

```sh
cp .env.example .env
./artisan migrate --seed       # demo login: test@example.com / password
./artisan serve                # http://127.0.0.1:8000
./artisan serve:tls            # https://127.0.0.1:8443 (self-signed), proxying to :8000
./artisan queue:work           # in another terminal
./artisan schedule:work
./artisan test                 # 76 end-to-end checks
```

## What it looks like

Routes (`routes/web.s`):

```asm
global_middleware LogRequests

route_group "", av_mw_session, av_mw_csrf
    route GET,  "/",             HomeController_index, "home"
    route GET,  "/hello/{name}", HomeController_hello, "hello"
    route POST, "/login",        AuthController_login, "", av_mw_guest
    route GET,  "/dashboard",    DashboardController_index, "dashboard", av_mw_auth
end_group

route_group "/api", av_mw_token
    api_resource "/posts", PostController, "posts"
end_group
```

A controller:

```asm
controller HomeController_hello
    sub rsp, 8                    # keep the stack 16-byte aligned
    param "name"                  # -> rax = ptr, rdx = len
    view_with "name", rax, rdx
    view "hello"                  # resources/views/hello.html
    add rsp, 8
    ret
```

A model with a full REST controller, where `$fillable` and `$hidden` are enforced:

```asm
model Post, "posts", "title,body"
model_controller PostController, Post     # index/store/show/update/destroy
```

A template:

```html
@extends('layouts.app')
@section('title', 'Dashboard')
@section('content')
  <h1>Hello, {{ user_name }}</h1>
  @foreach(notes)
    <p>{{ body }}</p>
    <form method="POST" action="/notes/{{ id }}">@csrf @method('DELETE')<button>Delete</button></form>
  @endforeach
@endsection
```

Middleware is onion-style. It receives `$next` in `rdi`:

```asm
middleware LogRequests
    push rbx
    push r12
    sub rsp, 40
    mov rbx, rdi            # $next
    call av_now_us          # before
    mov r12, rax
    call rbx                # $next($request)
    ...                     # after: add an X-Response-Time header
    add rsp, 40
    pop r12
    pop rbx
    ret
```

A queued job and a scheduled task:

```asm
job "SendWelcomeEmail", SendWelcomeEmail      # handler(rdi = payload, rsi = len) -> 0 = success
schedule 3600, PruneSessions, "prune-expired-sessions"
```

## Feature map

| Laravel | Asmvel |
|---|---|
| Routing, groups, named routes, `{params}`, resource routes | `route`, `route_group`, `api_resource` macros; the table lives in a linker section |
| Middleware (global, group, route) | onion pipeline: `global_middleware`, group and route lists |
| Blade | `{{ }}` escaped, `{!! !!}`, `@if/@else`, `@foreach`, `@extends/@section/@yield`, `@include`, `@csrf`, `@method` |
| Eloquent (basic) | `model` + `model_controller`: JSON CRUD, `$fillable`, `$hidden`, 404/422 handling |
| Migrations | `migrate`, `migrate:rollback` (batches), `migrate:fresh --seed`, `db:seed` |
| Sessions + flash | database sessions, 160-bit ids, regenerated on login and logout, flash data that lasts one request |
| CSRF | `_token` field or `X-CSRF-TOKEN` header, constant-time compare, 419 on failure, `/api/*` exempt |
| Auth | PBKDF2-HMAC-SHA256 (600k iterations, SHA-NI accelerated), `auth`/`guest` middleware |
| Sanctum-style tokens | `POST /api/tokens`; only the SHA-256 of each token is stored; `Authorization: Bearer` |
| Queues | `jobs` table, forked workers, retry with backoff, `failed_jobs` |
| Scheduler | `schedule:work`, `schedule:run` (for cron), `schedule:list` |
| Error pages | `resources/views/errors/<code>.html`, or JSON for API clients |
| `.env` | `.env` file; real environment variables take priority |
| `php artisan` | `build/app <command>`, plus `./artisan` for build, serve and scaffolding |

## Runtime model

- **Process per connection.** The server accepts a connection and `fork`s, and the child handles exactly one request.
  - Each child gets static buffers and an 8 MB bump arena.
  - Nothing needs freeing, and a crash only kills one request: a SIGSEGV handler still returns a 500.
- **Connections.** Every response sends `Connection: close`.
  - The Go proxy keeps HTTP/2 and keep-alive connections open to the browser.
- **Request limits.**
  - Headers: 32 KB.
  - Bodies: 1 MB, `Content-Length` only.
  - The proxy buffers chunked and HTTP/2 bodies into `Content-Length` bodies.
  - 15 s socket timeouts.
- **Security headers.** Always sent: `nosniff`, `X-Frame-Options`, `Referrer-Policy`.
- **Database.** SQLite in WAL mode with `foreign_keys=ON` and a 5 s busy timeout.

## Limits

This is a prototype.

- **Platform:** Linux x86-64 only.
- **Validation:** none beyond what each controller does by hand.
- **Login throttling:** none.
- **ORM:** no relationships and no query builder; the ORM runs plain SQL with bound parameters.
- **Templates:** a template can only read variables, row columns, `env.*`, `session.*`, `auth.id` and `csrf_token`. There are no expressions.
- **Network exposure:**
  - The server trusts `X-Forwarded-Proto`, but only to decide the cookie `Secure` flag.
  - Keep it on `127.0.0.1` behind the proxy. That is the default `APP_HOST`.
- **Password hashing:** uses PBKDF2 because it fits in a few hundred lines of assembly. Argon2id would be the stronger choice for production.
