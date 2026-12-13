// Dedicated Bun.sh / Laravel.com-grade documentation for ALL 22 Asmvel packages.
// Each package page pairs curated guides, .env config tables, and runnable assembly examples
// with live auto-hydrated symbols, macros, CLI commands, and source links from ../registry/docs/<pkg>.json.
window.ASMVEL_PKG_GUIDES = {
  pal: {
    group: 'Core & Runtime Packages',
    title: 'asmvel/pal — Cross-Platform PAL',
    lead: 'Unified OS and ISA abstraction across Linux (x86-64, ARM64, RISC-V 64), macOS (Apple Silicon & Intel), Windows x86-64, and Freestanding Embedded (<64 KiB SRAM).',
    html: `
      <h2 id="overview">Overview &amp; Targets</h2>
      <p>Every platform-specific syscall, I/O poller, monotonic clock, and CSPRNG lives behind <code>packages/pal/targets/&lt;triple&gt;/</code>. Select a target at assemble time with <code>ASMVEL_TARGET=&lt;triple&gt;</code>, or enable the <code>&lt;64 KiB</code> embedded SRAM profile with <code>--defsym AV_EMBEDDED=1</code>.</p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Target</th><th>I/O Engine</th><th>Clock &amp; CSPRNG</th><th>Optimizations</th></tr></thead>
          <tbody>
            <tr><td><code>linux-x86_64</code></td><td><code>epoll</code> + raw <code>syscall</code></td><td><code>CLOCK_MONOTONIC</code> + <code>getrandom</code></td><td>Zero-copy <code>sendfile(2)</code>, prefork <code>SO_REUSEPORT</code></td></tr>
            <tr><td><code>linux-aarch64</code></td><td><code>epoll_pwait</code> + <code>svc #0</code></td><td><code>CLOCK_MONOTONIC</code> + <code>getrandom</code></td><td><code>TCP_NODELAY</code>, zero-copy <code>sendfile</code></td></tr>
            <tr><td><code>linux-riscv64</code></td><td><code>epoll_pwait</code> + <code>ecall</code></td><td><code>CLOCK_MONOTONIC</code> + <code>getrandom</code></td><td><code>TCP_NODELAY</code>, zero-copy <code>sendfile</code></td></tr>
            <tr><td><code>macos-arm64</code> / <code>x86_64</code></td><td><code>kqueue</code> + <code>libSystem</code></td><td><code>clock_gettime_nsec_np</code> + <code>arc4random_buf</code></td><td><code>TCP_NODELAY</code> + <code>SO_NOSIGPIPE</code></td></tr>
            <tr><td><code>windows-x86_64</code></td><td><code>WSAPoll</code> + Winsock2</td><td><code>GetTickCount64</code> + <code>BCryptGenRandom</code></td><td>Win64 ABI shadow space, <code>TCP_NODELAY</code></td></tr>
            <tr><td><code>embedded</code></td><td>Weak board HAL (<code>av_emb_*</code>)</td><td><code>av_emb_clock_ns</code> + <code>av_emb_entropy</code></td><td><strong>59.5 KiB</strong> static SRAM, zero heap/syscalls</td></tr>
          </tbody>
        </table>
      </div>
      <h2 id="usage">Calling PAL Primitives Directly</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Monotonic Timing &amp; Zero-Copy Sendfile</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

action_fn timed_operation
    call av_pal_clock_ns          # rax = monotonic nanoseconds
    mov  r12, rax
    # ... work ...
    call av_pal_clock_ns
    sub  rax, r12                 # elapsed nanoseconds in rax
end_fn</pre>
      </div>`
  },
  core: {
    group: 'Core & Runtime Packages',
    title: 'asmvel/core — Runtime, Arena & DSL',
    lead: 'Bump-allocated per-request arena, SIMD SSE2 string/JSON engine, .env parser, TCP client, filesystem helpers, and the asmvel.inc ergonomic macro DSL.',
    html: `
      <h2 id="arena">Per-Request Bump Arena</h2>
      <p>Allocating memory in Asmvel never calls <code>malloc</code> on the hot path. <code>av_alloc(size)</code> advances an aligned pointer inside the worker’s bump arena, and <code>av_arena_reset</code> reclaims everything in <code>O(1)</code> after each request.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Slices, SIMD &amp; String Builder</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

action_fn build_greeting
    call av_sb_reset
    cstr rdi, "Hello, "
    call av_sb_cstr
    cstr rdi, "APP_NAME"
    cstr rsi, "Asmvel"
    call av_env_or
    mov  rdi, rax
    call av_sb_cstr
    call av_sb_finish             # rax = ptr, rdx = len
end_fn</pre>
      </div>
      <h2 id="simd">Hardware SSE2 String Primitives</h2>
      <p><code>av_strlen</code>, <code>av_find</code>, <code>av_streq_ci</code>, and <code>av_out_json_str</code> process 16 bytes per iteration using page-safe SSE2 loads (<code>movdqu</code> + <code>pcmpeqb</code> + <code>pmovmskb</code>), powering 78k+ RPS HTTP/1.1 throughput.</p>`
  },
  console: {
    group: 'Core & Runtime Packages',
    title: 'asmvel/console — CLI Dispatcher',
    lead: 'Application binary entry point, linker-section console commands, option/flag parsing, and built-in maintenance & inspection commands.',
    html: `
      <h2 id="commands">Registering Custom Console Commands</h2>
      <p>Declare a command anywhere in <code>app/Console/</code> using the <code>command</code> macro. The linker gathers all commands into <code>asmvel_commands</code> automatically:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Console/SyncBilling.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

command "billing:sync", cmd_billing_sync, "Synchronize pending invoices [--dry-run]"

action_fn cmd_billing_sync
    cstr rdi, "--dry-run"
    call av_has_flag
    test eax, eax
    jnz 10f
    cstr rdi, "Syncing invoices...\n"
    call av_print_cstr
10: xor eax, eax
end_fn</pre>
      </div>`
  },
  http: {
    group: 'HTTP & Transport Packages',
    title: 'asmvel/http — HTTP/1.1, HTTP/2 & Router',
    lead: 'Strict RFC 9110/9112 HTTP/1.1, RFC 9113 HTTP/2 (h2/h2c) + RFC 7541 HPACK/Huffman, zstd/br/gzip content negotiation, RFC 9457/9530/8297, router, and epoll prefork server.',
    html: `
      <h2 id="routing">Routing, Middleware &amp; Compression</h2>
      <p><code>packages/http</code> enforces strict RFC 9110/9112 framing (rejecting request smuggling, duplicate <code>Host</code>, CTL header bytes, malformed chunk CRLFs) and automatically negotiates <code>zstd</code> &gt; <code>br</code> &gt; <code>gzip</code> by RFC 9110 &sect;12.5.3 q-values.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Nested Groups, Early Hints &amp; SSE</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route_group "/api"
    route_group "/v1", av_mw_api_throttle
        route "GET", "/stream", StreamController_events, "api.stream"
    end_group
end_group

controller_fn StreamController_events
    early_hints "&lt;/app.css&gt;; rel=preload; as=style"
    sse_begin
    sse_event "ready", "{\"protocol\":\"h2/h3\"}"
end_fn</pre>
      </div>
      <h2 id="env">Configuration</h2>
      <div class="table-wrap"><table><thead><tr><th>Env Key</th><th>Default</th><th>Purpose</th></tr></thead><tbody>
        <tr><td><code>APP_PORT</code></td><td><code>8000</code></td><td>HTTP/1.1 &amp; HTTP/2 (<code>h2c</code>) bind port</td></tr>
        <tr><td><code>WORKERS</code></td><td>CPU count</td><td>Prefork + <code>epoll</code> worker processes</td></tr>
        <tr><td><code>MAX_BODY_SIZE</code></td><td><code>67108864</code></td><td>Demand-paged <code>mmap</code> body limit (bytes)</td></tr>
        <tr><td><code>CORS_ALLOWED_ORIGINS</code></td><td>empty</td><td>Comma-separated origins or <code>*</code></td></tr>
      </tbody></table></div>`
  },
  tls: {
    group: 'HTTP & Transport Packages',
    title: 'asmvel/tls — TLS 1.3 PQ & HTTP/3 QUIC',
    lead: 'Strict TLS 1.3 (RFC 8446) with Post-Quantum Hybrid X25519MLKEM768, HTTP/2 ALPN, native OpenSSL 3.5 HTTP/3 over QUICv1 + QPACK (RFC 9114/9204), and outbound TLS client.',
    html: `
      <h2 id="serve-tls">Co-Hosted HTTP/3 + HTTP/2 + HTTP/1.1</h2>
      <p><code>anvil serve:tls</code> binds TCP and UDP on <code>TLS_PORT</code> simultaneously, advertising <code>Alt-Svc: h3=":8443"; ma=86400</code> and HSTS preload while rejecting legacy TLS 1.0/1.1/1.2 handshakes:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env &amp; CLI</button></div></div>
        <pre class="code-body">TLS_PORT=8443
TLS_CERT=storage/tls/cert.pem
TLS_KEY=storage/tls/key.pem
TLS_PQ_GROUPS=X25519MLKEM768:X25519

$ anvil serve:tls       # Co-hosted TLS 1.3 + h2 + HTTP/3 QUIC
$ anvil serve:h3        # Standalone HTTP/3 QUIC server</pre>
      </div>
      <h2 id="outbound">Outbound TLS 1.3 Client</h2>
      <p>Used internally by <code>packages/storage</code> (S3/R2), <code>packages/ai</code> (<code>--send</code>), and <code>packages/mail</code> (SMTPS/STARTTLS) via <code>av_tls_client_wrap(fd, sni_host, verify_peer)</code>.</p>`
  },
  rpc: {
    group: 'HTTP & Transport Packages',
    title: 'asmvel/rpc — JSON-RPC 2.0 & HTTP/2 gRPC',
    lead: 'Native JSON-RPC 2.0 dispatcher, Protocol Buffers v3 wire encoder/decoder, and HTTP/2 (h2c) gRPC server achieving 7,823.8 RPS on live MySQL JOINs.',
    html: `
      <h2 id="grpc">Registering JSON-RPC &amp; gRPC Methods</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/rpc.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route "POST", "/rpc", av_rpc_dispatch, "rpc"
rpc_method  "math.sum",             Rpc_sum
grpc_method "/catalog.Catalog/Get", Grpc_getItem</pre>
      </div>
      <p>Run <code>anvil serve:grpc</code> to expose registered <code>grpc_method</code> handlers over RFC 9113 HTTP/2 with 5-byte length-prefixed Protobuf framing and <code>grpc-status: 0</code> trailers.</p>`
  },
  database: {
    group: 'Data & Storage Packages',
    title: 'asmvel/database — ORM & Multi-DB Drivers',
    lead: 'SQLite WAL plus pure-assembly wire drivers for MySQL 8.4 (caching_sha2_password + RSA-OAEP) and PostgreSQL (SCRAM-SHA-256), with batched eager loading, pagination, soft deletes & migrations.',
    html: `
      <h2 id="models">Models, Eager Loading &amp; Pagination</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Controllers/ChirpController.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

model Author, "authors", fillable="username"
model Chirp,  "chirps",  fillable="text,author_id", soft_deletes=1, per_page=50
belongs_to Chirp, "author", Author, "author_id"

controller_fn ChirpController_index
    respond_json
    query           Chirp
    mov             rbx, rax
    q_with          rbx, "author"      # 1 batched IN (...) query, zero N+1
    q_order_by      rbx, "id", 1
    q_paginate_json rbx, 50
end_fn</pre>
      </div>
      <h2 id="db-env">Multi-Database Configuration</h2>
      <div class="table-wrap"><table><thead><tr><th><code>DB_CONNECTION</code></th><th>Driver</th><th>Auth &amp; Protocol</th></tr></thead><tbody>
        <tr><td><code>sqlite</code></td><td>SQLite3 WAL</td><td>Embedded file or <code>:memory:</code></td></tr>
        <tr><td><code>mysql</code></td><td>Pure x86-64 assembly</td><td>MySQL 8.4 binary protocol + <code>caching_sha2_password</code> + RSA-OAEP</td></tr>
        <tr><td><code>pgsql</code></td><td>Pure x86-64 assembly</td><td>PostgreSQL v3 wire + <code>SCRAM-SHA-256</code></td></tr>
      </tbody></table></div>`
  },
  redis: {
    group: 'Data & Storage Packages',
    title: 'asmvel/redis — Pure-Asm RESP2 Client',
    lead: 'Zero-dependency pure-assembly Redis RESP2 TCP client powering distributed sessions, caching, fixed-window rate limits, and job queues.',
    html: `
      <h2 id="redis-usage">Usage &amp; Configuration</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env &amp; Assembly Calls</button></div></div>
        <pre class="code-body"># .env
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_PASSWORD=
REDIS_DB=0

# Set key with 60s TTL:
strlit rdi, rsi, "session:42"
strlit rdx, rcx, "{\"user\":1}"
mov r8d, 60
call av_redis_set</pre>
      </div>`
  },
  cache: {
    group: 'Data & Storage Packages',
    title: 'asmvel/cache — Cache & Rate Limiting',
    lead: 'Database or Redis backed key-value cache store and fixed-window ThrottleRequests middleware with Retry-After headers.',
    html: `
      <h2 id="cache-api">Cache Store &amp; Rate Limiter</h2>
      <p>Configure <code>CACHE_STORE=database|redis</code>. Attach <code>av_mw_api_throttle</code> to any <code>route_group</code> or call <code>av_cache_get</code> / <code>av_cache_put</code> / <code>av_rate_limit_hit</code> directly. Clear stale entries with <code>anvil cache:clear</code>.</p>`
  },
  storage: {
    group: 'Data & Storage Packages',
    title: 'asmvel/storage — Multi-Disk & Native S3/R2',
    lead: 'Multi-disk storage (public, local, memory, s3) with XSS-safe content-sniffed uploads and a built-in pure-assembly AWS Signature Version 4 S3 / Cloudflare R2 / MinIO client.',
    html: `
      <h2 id="s3-config">AWS S3 / Cloudflare R2 / MinIO Setup</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env + DSL</button></div></div>
        <pre class="code-body">FILESYSTEM_DISK=s3            # public | local | memory | s3
FILESYSTEM_ROOT=storage/app
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_DEFAULT_REGION=auto
AWS_BUCKET=my-bucket
AWS_ENDPOINT=https://&lt;account&gt;.r2.cloudflarestorage.com

# Controller DSL:
storage_write r12, r13, r14, r15
storage_get   r12, r13</pre>
      </div>
      <div class="callout warn"><div class="callout-title">Security</div>Uploaded files receive content-sniffed extensions (never client-supplied extensions), and <code>/storage/</code> refuses inline HTML/SVG/JS execution.</div>`
  },
  auth: {
    group: 'Auth, Views & i18n Packages',
    title: 'asmvel/auth — Sessions, CSRF & Gates',
    lead: 'DB/Redis sessions with fixation regeneration, CSRF tokens, login/logout, encrypted remember-me cookies, SHA-256 bearer API tokens, password resets, email verification, and authorization gates.',
    html: `
      <h2 id="auth-mw">Built-In Middleware &amp; Gates</h2>
      <p>Protect web routes with <code>av_mw_auth</code>, <code>av_mw_guest</code>, and <code>av_mw_verified</code>, or protect JSON APIs with <code>av_mw_auth_token</code>. Register fine-grained authorization policies via <code>av_gate_define</code> and enforce them via <code>av_authorize</code> or <code>@can(...)</code> in views.</p>`
  },
  validation: {
    group: 'Auth, Views & i18n Packages',
    title: 'asmvel/validation — 37 Declarative Rules',
    lead: 'Pipe-delimited validation rules with localized messages, custom rule hooks, automatic 422 JSON responses, and web flash-error redirects.',
    html: `
      <h2 id="val-ex">Validating Requests</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Controller Validation</button></div></div>
        <pre class="code-body">controller_fn ProfileController_update
    validate "name:required|string|max:120;email:required|email|unique:users,email", .Lfail
    # Validated input ready!
.Lfail:
end_fn</pre>
      </div>
      <p>Supports all 37 rules: <code>required</code>, <code>nullable</code>, <code>string</code>, <code>integer</code>, <code>numeric</code>, <code>boolean</code>, <code>email</code>, <code>url</code>, <code>alpha</code>, <code>alpha_num</code>, <code>alpha_dash</code>, <code>min</code>, <code>max</code>, <code>between</code>, <code>size</code>, <code>in</code>, <code>not_in</code>, <code>confirmed</code>, <code>same</code>, <code>different</code>, <code>unique</code>, <code>exists</code>, <code>regex</code>, <code>starts_with</code>, <code>ends_with</code>, <code>date</code>, <code>before</code>, <code>after</code>, <code>ip</code>, <code>ipv4</code>, <code>uuid</code>, <code>json</code>, <code>file</code>, <code>image</code>, <code>mimes</code>, <code>gt</code>, <code>lt</code>.</p>`
  },
  view: {
    group: 'Auth, Views & i18n Packages',
    title: 'asmvel/view — Pure-Asm AOT Templates',
    lead: 'Full layout/section/directive template engine compiled ahead-of-time into native x86-64 machine code by anvil view:cache (zero Python, zero runtime parsing).',
    html: `
      <h2 id="directives">Directives &amp; AOT Compilation</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">resources/views/home.html</button></div></div>
        <pre class="code-body">@extends('layouts.app')
@section('title', 'Home — ' . $app)
@section('content')
  @forelse($posts as $post)
    &lt;article&gt;&lt;h2&gt;{{ $post-&gt;title }}&lt;/h2&gt;&lt;/article&gt;
  @empty
    &lt;p&gt;No posts yet.&lt;/p&gt;
  @endforelse
@endsection</pre>
      </div>
      <p>Run <code>anvil view:cache</code> to invoke <code>tools/anvil/viewc.s</code> and compile every <code>.html</code> template directly into native x86-64 instructions linked into <code>build/app</code>.</p>`
  },
  inertia: {
    group: 'Auth, Views & i18n Packages',
    title: 'asmvel/inertia — Inertia.js v1/v2 Server',
    lead: 'Complete Inertia.js v1/v2 server protocol: HTML5 data-page shell, X-Inertia JSON responses, Vary: X-Inertia, 409 version-mismatch reload, 303 PUT/PATCH/DELETE redirects, and partial reloads.',
    html: `
      <h2 id="inertia-ex">Rendering SPA Pages</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Inertia Controller</button></div></div>
        <pre class="code-body">controller_fn DashboardController_index
    inertia_lit "Dashboard", "{\"user\":\"Alice\",\"metrics\":[1,2,3]}"
end_fn</pre>
      </div>`
  },
  lang: {
    group: 'Auth, Views & i18n Packages',
    title: 'asmvel/lang — Localization (i18n)',
    lead: 'JSON translation dictionaries (lang/<locale>.json), placeholder interpolation (:seconds, :attribute), session persistence, and locale middleware.',
    html: `
      <h2 id="i18n-env">Configuration</h2>
      <p>Set <code>APP_LOCALE=en</code>, <code>APP_FALLBACK_LOCALE=en</code>, and <code>APP_LOCALES=en,es</code>. Visiting any route with <code>?lang=es</code> switches the active session locale and updates <code>&lt;html lang&gt;</code>, validation messages, and <code>@lang()</code> / <code>__()</code> calls.</p>`
  },
  queue: {
    group: 'Async & Mail Packages',
    title: 'asmvel/queue — Background Jobs & Scheduler',
    lead: 'Database or Redis job queues with named queues (--queue=mail,default), exponential retry backoff, dead-letter failed_jobs management, and cron task scheduler.',
    html: `
      <h2 id="queue-cli">Worker &amp; Failed-Job Commands</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Queue CLI</button></div></div>
        <pre class="code-body">$ anvil queue:work --queue=mail,default
$ anvil queue:failed
$ anvil queue:retry all
$ anvil queue:flush
$ anvil schedule:list</pre>
      </div>`
  },
  events: {
    group: 'Async & Mail Packages',
    title: 'asmvel/events — Sync & Queued Event Bus',
    lead: 'Zero-reflection linker-section event dispatcher supporting synchronous listeners and background queued_listener handlers.',
    html: `
      <h2 id="events-ex">Subscribing &amp; Dispatching</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Events</button></div></div>
        <pre class="code-body">listener        "user.registered", AuditLog_onRegister
queued_listener "user.registered", SendWelcomeEmail_job</pre>
      </div>`
  },
  mail: {
    group: 'Async & Mail Packages',
    title: 'asmvel/mail — MIME, SMTP, SMTPS & STARTTLS',
    lead: 'RFC 5322 quoted-printable HTML email builder with CRLF injection protection and log, plain SMTP, implicit SMTPS, and STARTTLS transports over native TLS 1.3.',
    html: `
      <h2 id="mail-env">Configuration</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env Mailer</button></div></div>
        <pre class="code-body">MAIL_MAILER=starttls       # log | smtp | smtps | starttls
MAIL_HOST=smtp.example.com
MAIL_PORT=587
MAIL_USERNAME=postmaster
MAIL_PASSWORD=secret</pre>
      </div>`
  },
  crypto: {
    group: 'Testing, GPU, AI & Security Packages',
    title: 'asmvel/crypto — Argon2id, bcrypt, AES-NI & SHA-NI',
    lead: 'Hardware-accelerated SHA-256 (NIST FIPS 180-4), AES-256-CBC + HMAC authenticated encryption, RFC 9106 Argon2d/i/id, OpenBSD bcrypt ($2y$), PBKDF2, and signed URLs.',
    html: `
      <h2 id="crypto-cli">Password Hashing &amp; Encryption</h2>
      <p>Defaults to <strong>Argon2id</strong> (<code>m=65536, t=4, p=1</code>) with automatic transparent rehash on login. Manage keys and payloads via <code>anvil key:generate</code>, <code>anvil encrypt</code>, <code>anvil decrypt</code>, and <code>anvil hash:check</code>.</p>`
  },
  testing: {
    group: 'Testing, GPU, AI & Security Packages',
    title: 'asmvel/testing — Pure-Asm Unit & E2E Framework',
    lead: 'Native x86-64 unit testing and microsecond in-process E2E HTTP testing framework (test_case, assertions, test:run) plus public RFC spec suites in tests/specs/.',
    html: `
      <h2 id="test-ex">Writing Pure-Assembly Tests</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">tests/Feature/ApiTest.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

test_case "Feature/HTTP", "GET /api/health returns 200 JSON", test_health
test_fn test_health
    test_get_json "/api/health"
    assert_status 200
    assert_ctype  "application/json"
    assert_body_contains "\"framework\":\"asmvel\""
end_fn</pre>
      </div>
      <p>Run <code>anvil test:unit</code> (0 ms!) or <code>make test-specs</code> to verify all pure-assembly tests plus official NIST FIPS 180-4, RFC 9106 Argon2, OpenBSD bcrypt, and RFC 8259 JSONTestSuite vectors.</p>`
  },
  gpu: {
    group: 'Testing, GPU, AI & Security Packages',
    title: 'asmvel/gpu — CUDA PTX, ROCm, Vulkan & SIMD',
    lead: 'Zero-SDK pure-assembly multi-vendor GPU acceleration: NVIDIA CUDA Driver API (PTX kernel launch), AMD ROCm/HIP, Vulkan Compute, OpenCL, and hardware SSE2/AVX2 SIMD fallback.',
    html: `
      <h2 id="gpu-probe">Probing Hardware &amp; Launching CUDA PTX Kernels</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">CLI &amp; Native CUDA / SIMD API</button></div></div>
        <pre class="code-body">$ anvil gpu:info
  Active Backend : cuda
  Device         : NVIDIA RTX 2000 Ada Generation Laptop GPU
  CPU SIMD Caps  : SSE2 AES-NI AVX2 SHA-NI

# Launch a PTX kernel on NVIDIA GPU or run 4-wide SSE2 vector math:
call av_gpu_vec_add_f32     # dst[i] = a[i] + b[i]
call av_gpu_dot_f32         # sum(a[i] * b[i]) -> xmm0</pre>
      </div>`
  },
  ai: {
    group: 'Testing, GPU, AI & Security Packages',
    title: 'asmvel/ai — AI-First Core & Diagnostics',
    lead: 'Built-in secret-scrubbed diagnostic bundles (anvil ai:diagnose --send over native pure-assembly TLS 1.3), localhost-gated /_ai/context endpoint, and 4 installable Agent Skills.',
    html: `
      <h2 id="ai-cli">Diagnose &amp; Send to Any LLM</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">AI Diagnostics CLI</button></div></div>
        <pre class="code-body">$ anvil ai:diagnose --json
$ AI_API_URL=http://127.0.0.1:11434/v1/chat/completions anvil ai:diagnose --send
$ anvil skill:install .agents/skills</pre>
      </div>`
  }
};
