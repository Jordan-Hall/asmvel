# Asmvel

A Laravel-shaped web framework written in x86-64 assembly (GNU as, Intel syntax, Linux).
SQLite is the only library it links. A small Go sidecar handles TLS: HTTPS and HTTP/2 for the browser, and SMTPS or STARTTLS for outgoing mail.

```
framework/   ~23k lines of assembly: HTTP/1.1 server, router, middleware, Blade-style
             views, Eloquent-style ORM, validation, sessions, auth, mail, queue,
             scheduler, cache, events, encryption, hashing, localization
app/         your controllers, middleware, models, jobs, listeners, policies, commands
routes/      web.s and api.s, written with route macros
resources/   Blade-style templates (layouts, auth pages, profile, emails, errors)
lang/        JSON translations (es.json ships as an example)
database/    SQL migrations with "-- @down" sections, plus seeders
tls/         Go sidecar: HTTPS/HTTP2 reverse proxy and an SMTP TLS relay
artisan      Python dev CLI: build, serve, serve:tls, test, make:*
```

## Quick start

Requirements:
- Linux x86-64, `as`, `gcc` (used only to link), `make` and `libsqlite3.so.0`.
- Python 3, for the `artisan` dev CLI and the test suite.
- Go, or the toolchain in `.toolchain/`, for the TLS sidecar only.

```sh
cp .env.example .env
./artisan key:generate         # writes APP_KEY=base64:... into .env
./artisan migrate --seed       # demo login: test@example.com / password
./artisan storage:link         # public/storage -> storage/app/public (uploads)
./artisan serve                # http://127.0.0.1:8000
./artisan serve:tls            # https://127.0.0.1:8443 (self-signed), proxying to :8000
./artisan queue:work           # in another terminal
./artisan schedule:work
./artisan test                 # 244 end-to-end checks
```

## What it looks like

Routes (`routes/web.s`):

```asm
global_middleware LogRequests
throttle PasswordResetThrottle, 6, 60          # throttle:6,1

route_group "", av_mw_session, av_mw_locale, av_mw_csrf
    route GET,  "/",                   HomeController_index, "home"
    route POST, "/login",              AuthController_login, "", av_mw_guest
    route POST, "/forgot-password",    PasswordReset_store,  "password.email", av_mw_guest, PasswordResetThrottle
    route GET,  "/verify-email/{id}/{hash}", Verify_verify,  "verification.verify", av_mw_auth, av_mw_signed
    route GET,  "/dashboard",          DashboardController_index, "dashboard", av_mw_auth, av_mw_verified
end_group

throttle ApiThrottle, 60, 60
route_group "/api", av_mw_token, ApiThrottle
    api_resource "/posts", PostController, "posts"
end_group
```

A controller that validates and redirects:

```asm
controller NoteController_store
    sub rsp, 40
    validate "body:required|string|max:2000", 9f  # 422 JSON or redirect back with errors
    input "body"                                 # -> rax = ptr, rdx = len
    ...
    flash "status", "Note saved."                # translated through lang/<locale>.json
    redirect_route "dashboard"
9:  add rsp, 40
    ret
```

A model and its REST controller. `$fillable` and `$hidden` are enforced, and relationships load eagerly:

```asm
model Post, "posts", fillable="title,body", soft_deletes=1, owner="user_id", rules="title:required|string|max:255"
model User, "users", fillable="name,email", hidden="password,api_token,remember_token"
belongs_to Post, "author", User, "user_id"
has_many   User, "posts",  Post, "user_id"
model_controller PostController, Post          # index (paginated)/store/show/update/destroy
```

A template:

```html
@extends('layouts.app')
@section('title', __('Dashboard'))
@section('content')
  <h1>Hello, {{ $user_name }}</h1>
  @forelse($notes as $note)
    <p>{{ $note->body }}</p>
    <small>{{ $note->created_at }}@if($loop->first) · newest @endif</small>
    @can('delete-note', $note->id)
      <form method="POST" action="{{ route('notes.destroy', $note->id) }}">@csrf @method('DELETE')<button>Delete</button></form>
    @endcan
  @empty
    <p>No notes yet.</p>
  @endforelse
@endsection
```

Events, queued jobs, gates, scheduled tasks and console commands:

```asm
listen        "Registered", LogRegisteredUser        # runs in the request
listen_queued "Registered", "SendWelcomeEmail"       # ShouldQueue
job "SendWelcomeEmail", SendWelcomeEmail             # handler(payload p, l) -> 0 = success
gate "delete-note", NotePolicy_delete
schedule 3600, PruneSessions, "prune-expired-sessions"
command "inspire", cmd_inspire, "Display an inspiring quote"
```

Middleware is onion-style. It receives `$next` in `rdi`:

```asm
middleware LogRequests
    push rbx
    push r12
    sub rsp, 40
    mov rbx, rdi            # $next
    call av_now_us
    mov r12, rax
    call rbx                # $next($request)
    ...                     # after: add an X-Response-Time header
```

## Feature map

| Laravel | Asmvel |
|---|---|
| Routing: groups, named routes, `{params}`, resource routes, `route()`, `url()` | `route`, `route_group`, `api_resource` macros; the route table is a linker section. `route:list` |
| Middleware: global, group, route | onion pipeline. Built in: `session`, `csrf`, `auth`, `guest`, `verified`, `signed`, `token`, `locale`, `throttle`, CORS, maintenance |
| Blade | `{{ }}`, `{!! !!}`, expressions, `@if/@elseif/@else/@unless`, `@foreach/@forelse` with `$loop`, `@extends/@section/@yield`, `@include`, `@csrf`, `@method`, `@error`, `@can`, `@json`, `@lang`, `__()`, `old()`, `route()`, `asset()` |
| Validation | `validate "field:rules;..."` covers 37 rules, including `required`, `email`, `url`, `unique`, `exists`, `confirmed`, `min`, `max`, `between`, `in`, `alpha_dash`, `date`, `uuid`, `ip`, `image`, `mimes`, `current_password`, `nullable`, `sometimes` and `bail`. Failures return 422 JSON, or for browsers a redirect back with errors and old input. Custom rules use `validation_rule` |
| Eloquent | query builder (`where`, `orderBy`, `latest`, `limit`, `paginate`), `belongs_to`/`has_many` with eager `with()`, timestamps, soft deletes, `$fillable`/`$hidden`, transactions |
| Migrations and seeders | `migrate`, `migrate:rollback` (batches), `migrate:fresh --seed`, `migrate:status`, `db:seed [--class=]` |
| Sessions and flash data | database sessions, regenerated on login and logout, flash data that lasts one request, `redirect()->back()` |
| CSRF | `_token` field or `X-CSRF-TOKEN` header, constant-time compare, 419 on failure; `/api/*` is exempt |
| Hashing | Argon2id by default (m=65536, t=4, p=1). Also argon2i, bcrypt (`$2y$`, verified against Python's `bcrypt`) and PBKDF2. `HASH_DRIVER`, `ARGON_*`, `BCRYPT_ROUNDS` |
| Breeze auth | login with throttling (5 attempts), registration, email verification (signed links), password reset (hashed tokens that expire), a profile page with avatar upload and email change, password update, account deletion, remember-me (400-day cookie, hashed token) |
| Authorization | `gate`, `av_allows`, `authorize` (403), `@can` |
| Sanctum-style tokens | `POST /api/tokens`; only the SHA-256 of each token is stored; `Authorization: Bearer` |
| Rate limiting | `throttle Name, max, decay`, keyed by user or IP. Sends `X-RateLimit-*` headers, and `Retry-After` with a 429 |
| Encryption | `Crypt::encryptString` format (AES-256-CBC + HMAC-SHA256), interoperable with Laravel. `key:generate`, `encrypt`, `decrypt`. Signed URLs |
| Cache | database store: get, put, remember, forget, increment. `cache:clear`, `cache:prune-stale` |
| Queues | `jobs` table, forked workers, retries with backoff, `failed_jobs`. `queue:work`, `queue:failed`, `queue:retry`, `queue:forget`, `queue:flush` |
| Scheduler | `schedule:work`, `schedule:run` (for cron), `schedule:list` |
| Events | `listen`, `listen_queued`, `event`; a listener returning non-zero stops propagation. `event:list` |
| Mail | MIME, quoted-printable HTML, RFC 2047 headers. Mailers: `log`, `smtp` (AUTH PLAIN) and `array`. TLS goes through the sidecar relay |
| Filesystem | `public` disk: `av_storage_put`, `delete`, `exists`, `url`. `storage:link`. Multipart uploads |
| Localization | `lang/<locale>.json`, `__()`, `APP_LOCALE`/`APP_FALLBACK_LOCALE`. `?lang=xx` is stored in the session (allowed values in `APP_LOCALES`). Validation messages and attribute names are translated too |
| Logging | Laravel line format, `LOG_LEVEL` (debug…emergency), `LOG_CHANNEL` (`single`, `daily`, `stderr`, `null`) |
| CORS | `CORS_ALLOWED_ORIGINS`, `CORS_SUPPORTS_CREDENTIALS`, `CORS_MAX_AGE`, `CORS_EXPOSED_HEADERS`; preflight on `/api/*` |
| Maintenance mode | `down [--secret=] [--with-secret] [--retry=] [--refresh=] [--status=]`, `up`, a bypass cookie |
| Health and about | `GET /up` (HTML or JSON), `about` |
| Error pages | `resources/views/errors/<code>.html`, or JSON for API clients |
| Trusted proxies | `TRUSTED_PROXIES`; `X-Forwarded-For` and `X-Forwarded-Proto` are honored only from listed peers |
| `php artisan` | `build/app <command>`; `./artisan` adds build, serve, serve:tls, test and the generators below |

`./artisan` generators:
- `make:controller`, `make:middleware`, `make:model`, `make:migration`, `make:view`, `make:job`, `make:seeder`
- `make:event`, `make:listener [--event=] [--queued]`
- `make:mail` (a class and an email view)
- `make:command [--command=app:name]`

## Runtime model

- **Process per connection.** The server `fork`s a worker for each connection, which then serves HTTP/1.1 keep-alive requests.
  - `KEEPALIVE_MAX` requests per connection (default 1000), with `KEEPALIVE_TIMEOUT` seconds idle between them (default 5).
  - Every request starts from a clean state: an 8 MB bump arena and static buffers, so there is nothing to free.
  - A crash only kills that worker; a SIGSEGV handler still answers 500.
- **Request limits.**
  - Headers: 32 KB (431 when exceeded).
  - Bodies: `MAX_BODY_SIZE`, default 8 MiB (413 when exceeded). Both `Content-Length` and chunked bodies are accepted.
  - Socket timeouts are 15 s.
- **Security headers.** Always sent: `nosniff`, `X-Frame-Options`, `Referrer-Policy`.
  - Uploads under `/storage/` are never served inline as HTML, SVG or JavaScript.
  - Stored files get a random name, with the extension taken from the content.
- **Database.** SQLite in WAL mode, with `foreign_keys=ON` and a 5 s busy timeout.
- **SHA-256.** Uses SHA-NI when the CPU has it, otherwise a portable path. Set `ASMVEL_NO_SHANI=1` to force the portable path.
- **TLS sidecar** (`build/asmvel-tls`):
  - HTTPS, HTTP/2, HSTS and an optional HTTP→HTTPS redirect.
  - Gzip for assets. HTML and JSON stay uncompressed unless you pass `-gzip all`, because compressing pages that contain secrets enables BREACH.
  - `smtp-relay` mode adds SMTPS or STARTTLS to outgoing mail.

## Configuration

`.env` is read at startup, and real environment variables take priority over it. `.env.example` lists the common keys.

| Area | Keys |
|---|---|
| Application | `APP_NAME`, `APP_ENV`, `APP_KEY`, `APP_URL`, `APP_HOST`, `APP_PORT` |
| Database and sessions | `DB_DATABASE`, `SESSION_LIFETIME`, `AUTH_PASSWORD_TIMEOUT` |
| Hashing | `HASH_DRIVER`, `ARGON_MEMORY`, `ARGON_TIME`, `ARGON_THREADS`, `BCRYPT_ROUNDS` |
| Mail | `MAIL_MAILER`, `MAIL_HOST`, `MAIL_PORT`, `MAIL_USERNAME`, `MAIL_PASSWORD`, `MAIL_FROM_ADDRESS`, `MAIL_FROM_NAME`, `MAIL_EHLO_DOMAIN`, `MAIL_TIMEOUT` |
| Logging | `LOG_CHANNEL`, `LOG_LEVEL` |
| Localization | `APP_LOCALE`, `APP_FALLBACK_LOCALE`, `APP_LOCALES` |
| CORS | `CORS_ALLOWED_ORIGINS`, `CORS_SUPPORTS_CREDENTIALS`, `CORS_MAX_AGE`, `CORS_EXPOSED_HEADERS` |
| Server | `TRUSTED_PROXIES`, `KEEPALIVE_MAX`, `KEEPALIVE_TIMEOUT`, `MAX_BODY_SIZE` |

## Platform

Asmvel runs on Linux x86-64 only. This cannot be configured away, because the code depends on both:
- **The instruction set.** The framework is x86-64 machine code using the SysV calling convention.
  - Encryption needs AES-NI, which every x86-64 CPU since about 2010 has. Without it, encryption stops with a clear error.
  - SHA-NI is optional.
- **The kernel ABI.** It makes raw Linux system calls (`fork`, `accept`, `setsockopt`, `rt_sigaction`, `symlink` and others) by number.

Supporting another platform would mean porting both:
- ARM64 needs a rewrite of the instructions.
- macOS or the BSDs need different syscall numbers and conventions.

To run it on another machine, use a Linux x86-64 container or VM.

## Where it differs from Laravel

These are deliberate choices.
- **Database:** SQLite is the only driver. Cache, queue and sessions use the database driver; Redis is not supported.
- **Password reset throttle:** "forgot password" and "reset password" share one throttle bucket (6 per minute). Breeze limits them separately.
- **Templates:** they are interpreted at request time, not compiled to code.
