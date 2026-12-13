// Complete 14-chapter Asmvel v0.1.0 Documentation (Laravel.com / Bun.sh gold-standard structure)
window.ASMVEL_DOCS = [
  {
    group: 'Getting Started',
    slug: 'installation',
    title: 'Installation & Quickstart',
    lead: 'Install the pure-assembly anvil CLI on Linux, macOS, Windows, or Embedded with zero C or Python dependencies, and ship your first 109 KiB HTTP/3 service in under a minute.',
    html: `
      <h2 id="one-line-install">One-Line Installer</h2>
      <p>Every platform ships its own prebuilt, <strong>100% pure-assembly <code>anvil</code> binary</strong> (no C shim, no Python interpreter, no Git clone required):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Shell / PowerShell</button></div></div>
        <pre class="code-body"># Linux (x86-64, ARM64, RISC-V 64) &amp; macOS (Apple Silicon, Intel):
$ curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh

# Windows x86-64 (PowerShell):
$ irm https://jordan-hall.github.io/asmvel/install.ps1 | iex

# Embedded / Freestanding (&lt;64 KiB static SRAM profile):
$ curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh -s -- --target=embedded</pre>
      </div>

      <h2 id="requirements">System Requirements</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Host / Target</th><th>Build Tools</th><th>Optional Runtime Shared Libs</th></tr></thead>
          <tbody>
            <tr><td><strong>Linux x86-64</strong></td><td>GNU <code>as</code>, <code>gcc</code> (linker only), <code>make</code></td><td><code>libsqlite3</code>, <code>libssl</code>/<code>libcrypto</code> (OpenSSL 3.5+ for TLS 1.3 &amp; HTTP/3), <code>libz</code>, <code>libzstd</code>, <code>libbrotlienc</code></td></tr>
            <tr><td><strong>Linux ARM64 / RISC-V 64</strong></td><td><code>aarch64-linux-gnu-*</code> / <code>riscv64-linux-gnu-*</code></td><td>None for pure-assembly HTTP runtime &amp; <code>anvil</code></td></tr>
            <tr><td><strong>macOS ARM64 / Intel</strong></td><td>Xcode Command Line Tools (<code>clang</code>)</td><td><code>libSystem</code> (built into macOS)</td></tr>
            <tr><td><strong>Windows x86-64</strong></td><td>MinGW-w64 (<code>gcc</code>/<code>as</code>)</td><td><code>ws2_32</code>, <code>bcrypt</code> (built into Windows)</td></tr>
            <tr><td><strong>Embedded / RTOS</strong></td><td>GNU <code>as</code> with <code>--defsym AV_EMBEDDED=1</code></td><td>Zero libc, zero syscalls, zero heap (&lt;64 KiB static SRAM)</td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="first-app">Your First Application</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Quickstart</button></div></div>
        <pre class="code-body">$ git clone https://github.com/Jordan-Hall/asmvel.git &amp;&amp; cd asmvel
$ make                          # builds 47 KiB anvil CLI + full demo app
$ cd examples/demo &amp;&amp; cp .env.example .env
$ ../../anvil key:generate      # generates 32-byte AES-256 APP_KEY
$ ../../anvil view:cache        # compiles templates AOT to x86-64 machine code
$ ../../anvil migrate --seed    # initializes database and demo user
$ ../../anvil serve             # HTTP/1.1 + HTTP/2 (h2c) on http://127.0.0.1:8000
$ ../../anvil serve:tls         # TLS 1.3 PQ + HTTP/2 (h2) + HTTP/3 (QUIC) on :8443</pre>
      </div>

      <h2 id="minimal-app">Minimal Standalone App</h2>
      <p>Because Asmvel is split into 20 opt-in packages, a minimal JSON API only links <code>pal</code>, <code>core</code>, <code>http</code>, and <code>console</code>—producing a binary under <strong>95 KiB</strong>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">asmvel.packages &amp; routes/web.s</button></div></div>
        <pre class="code-body"># asmvel.packages
framework_git = https://github.com/Jordan-Hall/asmvel.git
packages = pal core http console

# routes/web.s
.include "asmvel.inc"

route "GET", "/hello/{name}", HelloController_show, "hello"

controller_fn HelloController_show
    param "name"
    mov   r12, rax
    mov   r13, rdx
    respond_json
    json_obj
        json_field_lit "framework", "Asmvel"
        json_field_str "hello", r12, r13
    json_end
end_fn</pre>
      </div>
      <div class="callout tip">
        <div class="callout-title">Tip &mdash; No Framework Clone Needed</div>
        In a standalone app directory, run <code>anvil package:sync</code> to fetch only the framework packages into <code>.asmvel/framework/</code> via Git.
      </div>
    `
  },
  {
    group: 'Getting Started',
    slug: 'architecture',
    title: 'Architecture & Request Lifecycle',
    lead: 'Understand how Asmvel achieves 8,329 RPS, 109 KiB binaries, and 16.8 MiB peak RAM with zero garbage collector and zero reflection.',
    html: `
      <h2 id="directory-layout">Project Structure</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Path</th><th>Purpose</th></tr></thead>
          <tbody>
            <tr><td><code>asmvel.packages</code></td><td>Package manifest declaring official packages and direct <code>github.com/owner/repo[@ref]</code> dependencies.</td></tr>
            <tr><td><code>routes/</code></td><td>Nested route files (<code>web.s</code>, <code>api.s</code>, <code>admin/*.s</code>) auto-discovered recursively by <code>anvil build</code>.</td></tr>
            <tr><td><code>app/</code></td><td>Controllers, Models, Middleware, Jobs, Events, Listeners, Mailables, Migrations, Seeders (arbitrary nested folders supported).</td></tr>
            <tr><td><code>resources/views/</code></td><td>HTML templates compiled ahead-of-time into native x86-64 machine code by <code>anvil view:cache</code>.</td></tr>
            <tr><td><code>lang/</code></td><td>JSON translation files (<code>lang/en.json</code>, <code>lang/es.json</code>).</td></tr>
            <tr><td><code>storage/</code></td><td>Logs, local/public storage disks, AOT compiled views, and maintenance mode flag.</td></tr>
            <tr><td><code>build/app</code></td><td>Dead-stripped native ELF executable linked with <code>-Wl,--gc-sections,--as-needed,-s</code>.</td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="linker-sections">Zero-Cost Linker Section Registration</h2>
      <p>Instead of runtime reflection or startup registration code, every <code>route</code>, <code>command</code>, <code>model</code>, <code>listener</code>, <code>rpc_method</code>, and <code>compiled_view</code> macro emits a fixed-size descriptor into a custom ELF section marked with <code>"R"</code> (<code>SHF_GNU_RETAIN</code>).</p>
      <p>When linking with <code>--gc-sections</code>, unused framework functions are eliminated completely while registered routes, commands, and migrations remain intact—producing binaries between <strong>95 KiB and 216 KiB</strong>.</p>

      <h2 id="memory-model">Per-Request Bump Arena &amp; Lazy Demand-Paged Buffers</h2>
      <p>Each worker process owns a static bump arena (<code>av_alloc</code> / <code>av_dup</code>). Allocations advance a single pointer in 3 instructions. Once a response finishes writing to the socket, <code>av_arena_reset</code> resets the pointer to <code>0</code> in <code>O(1)</code>—eliminating <code>malloc</code> fragmentation and GC pause spikes.</p>
      <p>Large upload buffers (<code>req_buf</code>, up to <code>MAX_BODY_SIZE</code>) are lazily <code>mmap</code>'d so idle workers consume zero physical RAM pages until a large upload actually arrives.</p>

      <h2 id="concurrency">Prefork + Epoll Worker Pool</h2>
      <p><code>anvil serve</code> and <code>anvil serve:tls</code> bind the listening socket with <code>SO_REUSEPORT</code> / prefork workers (configured via <code>WORKERS=N</code>, defaulting to CPU count). Each worker runs an edge-efficient <code>epoll</code> event loop with HTTP keep-alive connection reuse, pipelining support, and non-blocking read/write timeouts.</p>
    `
  },
  {
    group: 'Getting Started',
    slug: 'anvil-cli',
    title: 'Anvil CLI & Generators',
    lead: 'Anvil is a 47 KiB compiled pure-assembly CLI that replaces build scripts, package managers, AOT compilers, and doc generators in a single binary.',
    html: `
      <h2 id="core-commands">Core Build &amp; Server Commands</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Command</th><th>Description</th></tr></thead>
          <tbody>
            <tr><td><code>anvil build</code></td><td>Incremental assemble (<code>as --fatal-warnings</code>) of changed <code>.s</code> files + dead-stripped link into <code>build/app</code>. Set <code>ASMVEL_DEBUG=1</code> to keep symbols.</td></tr>
            <tr><td><code>anvil serve</code></td><td>Build &amp; run prefork + <code>epoll</code> HTTP/1.1 &amp; HTTP/2 (<code>h2c</code>) server (<code>APP_PORT</code>, default 8000).</td></tr>
            <tr><td><code>anvil serve:tls</code></td><td>Co-host TLS 1.3 PQ (<code>X25519MLKEM768</code>) + HTTP/2 (<code>h2</code>) + HTTP/3 over QUICv1 on <code>TLS_PORT</code> (default 8443).</td></tr>
            <tr><td><code>anvil serve:h3</code></td><td>Standalone RFC 9114 HTTP/3 + RFC 9204 QPACK QUIC server.</td></tr>
            <tr><td><code>anvil serve:grpc</code></td><td>Standalone RFC 9113 HTTP/2 (<code>h2c</code>) gRPC + Protobuf v3 server.</td></tr>
            <tr><td><code>anvil view:cache</code></td><td>Native pure-assembly AOT compiler translating <code>resources/views/**/*.html</code> into x86-64 machine code.</td></tr>
            <tr><td><code>anvil view:clear</code></td><td>Remove AOT compiled views and rebuild.</td></tr>
            <tr><td><code>anvil doc [pkg]</code></td><td>Generate <code>docs/registry/</code> JSON API docs from <code>###</code> comments &amp; package READMEs, or display a package README in terminal.</td></tr>
            <tr><td><code>anvil test</code></td><td>Build and run the full end-to-end &amp; RFC spec test suite.</td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="pkg-commands">Package, AI &amp; Target Commands</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Package, AI &amp; Platform CLI</button></div></div>
        <pre class="code-body">$ anvil package:list                                   # Active packages, versions, libs
$ anvil package:sync                                   # Fetch/update framework packages via git
$ anvil package:add storage                            # Enable an official package
$ anvil package:remove mail                            # Disable a package
$ anvil package:install github.com/owner/repo@v0.1.0   # Direct GitHub import with @tag/@branch
$ anvil package:new my-plugin                          # Scaffold packages/my-plugin + README.md

$ anvil ai:diagnose [--json] [--out=FILE] [--send]     # Secret-scrubbed AI diagnostic bundle
$ anvil skill:list                                     # List built-in AI coding agent skills
$ anvil skill:install [.agents/skills]                 # Install 4 official SKILL.md packs
$ anvil target:list                                    # Inspect all 7 OS/ISA PAL targets</pre>
      </div>

      <h2 id="generators">Scaffolding Generators (Nested Folders Supported)</h2>
      <p>Every <code>make:*</code> generator supports arbitrary nested directory paths like <code>Admin/Billing/InvoiceController</code> and automatically computes safe ELF symbol prefixes:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Generators</button></div></div>
        <pre class="code-body">$ anvil make:controller Admin/UserController
$ anvil make:model Invoice
$ anvil make:middleware RequireAdmin
$ anvil make:migration create_invoices_table
$ anvil make:view admin.users.index
$ anvil make:job SendInvoicePdf
$ anvil make:event InvoicePaid
$ anvil make:listener NotifyAccountant
$ anvil make:mail InvoiceReceipt
$ anvil make:command BillingSync
$ anvil make:seeder InvoiceSeeder</pre>
      </div>
    `
  },
  {
    group: 'Core & HTTP',
    slug: 'assembly-dsl',
    title: 'Assembly DSL (asmvel.inc)',
    lead: 'Write clean, readable assembly without repetitive stack-alignment boilerplate. Include asmvel.inc at the top of every .s file.',
    html: `
      <h2 id="function-macros">ABI-Safe Function &amp; Controller Macros</h2>
      <p><code>controller_fn</code> and <code>action_fn</code> automatically emit <code>.globl</code>, push <code>rbp</code> and callee-saved registers (<code>rbx</code>, <code>r12</code>–<code>r15</code>), and maintain strict 16-byte System V AMD64 stack alignment before every C library call (OpenSSL, SQLite, zlib):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Controller Macro Ergonomics</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

controller_fn OrdersController_show
    param "id"                         # (rax=ptr, rdx=len)
    abort_if_zero rdx, 404
    mov   r12, rax
    mov   r13, rdx

    respond_json
    cache_control "private, max-age=30"
    json_obj
        json_field_str  "order_id", r12, r13
        json_field_lit  "currency", "USD"
        json_field_int  "total_cents", 4900
        json_field_bool "paid", 1
    json_end
end_fn</pre>
      </div>

      <h2 id="macro-reference">Essential DSL Reference</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Macro</th><th>Arguments</th><th>Behavior</th></tr></thead>
          <tbody>
            <tr><td><code>controller_fn</code> / <code>end_fn</code></td><td><code>name</code></td><td>ABI-safe controller prologue/epilogue saving <code>rbx, r12–r15</code>.</td></tr>
            <tr><td><code>route</code></td><td><code>METHOD, "/path", handler [, "name"]</code></td><td>Registers route in retained <code>asmvel_routes</code> linker section.</td></tr>
            <tr><td><code>route_group</code> / <code>end_group</code></td><td><code>"/prefix" [, mw]</code></td><td>Nests up to 6 levels deep, combining prefixes and middleware.</td></tr>
            <tr><td><code>strlit</code> / <code>cstr</code></td><td><code>reg1, reg2, "text"</code></td><td>Loads RIP-relative pointer (+ byte length for <code>strlit</code>) from <code>.rodata</code>.</td></tr>
            <tr><td><code>json_obj</code> / <code>json_end</code></td><td>—</td><td>Emits JSON object into the response output buffer with SIMD string escaping.</td></tr>
            <tr><td><code>json_input</code> / <code>input</code> / <code>param</code></td><td><code>"key"</code></td><td>Extracts field from JSON body, form body, query string, or route param into <code>(rax, rdx)</code>.</td></tr>
            <tr><td><code>validate</code></td><td><code>"rules", .Lfail</code></td><td>Validates request input; automatically responds 422 JSON or web redirect + flash errors on failure.</td></tr>
            <tr><td><code>problem_abort</code></td><td><code>status, "detail"</code></td><td>Emits RFC 9457 <code>application/problem+json</code> when client prefers Problem Details.</td></tr>
            <tr><td><code>early_hints</code></td><td><code>"&lt;/app.css&gt;; rel=preload; as=style"</code></td><td>Flushes RFC 8297 <code>103 Early Hints</code> before the main response.</td></tr>
            <tr><td><code>sse_begin</code> / <code>sse_event</code></td><td><code>"event", "data"</code></td><td>Streams WHATWG Server-Sent Events (<code>text/event-stream</code>).</td></tr>
          </tbody>
        </table>
      </div>

      <div class="callout warn">
        <div class="callout-title">Critical SysV ABI Rule</div>
        Always keep <code>rsp % 16 == 0</code> before calling any C library function (<code>libssl</code>, <code>libsqlite3</code>, <code>libc</code>). Using <code>controller_fn</code> / <code>action_fn</code> handles this automatically. Never use leading-zero GAS local labels like <code>01:</code> (parsed as octal); use <code>10:</code> or <code>.Lname:</code>.
      </div>
    `
  },
  {
    group: 'Core & HTTP',
    slug: 'routing',
    title: 'Routing & Middleware',
    lead: 'Declarative nested route groups, typed parameters, RESTful resource macros, onion middleware pipelines, CORS, and zero-downtime maintenance mode.',
    html: `
      <h2 id="defining-routes">Defining Routes &amp; Nested Groups</h2>
      <p>Place route files anywhere under <code>routes/</code> (including nested subfolders like <code>routes/api/v2.s</code>). Every file is automatically assembled and merged into the single route table:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/api.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route_group "/api"
    route_group "/v1", av_mw_api_throttle
        route "GET",    "/health",      HealthController_index, "api.health"
        route "GET",    "/posts",       PostController_index,   "posts.index"
        route "POST",   "/posts",       PostController_store,   "posts.store"
        route "GET",    "/posts/{id}",  PostController_show,    "posts.show"
        route "PATCH",  "/posts/{id}",  PostController_update,  "posts.update"
        route "DELETE", "/posts/{id}",  PostController_destroy, "posts.destroy"
        # Or expand all 5 CRUD routes in one macro:
        api_resource "/notes", NoteController, "notes", av_mw_auth_token
    end_group
end_group</pre>
      </div>

      <h2 id="onion-middleware">Onion Middleware Pipeline</h2>
      <p>Middleware wraps downstream handlers in true onion order (before-logic, <code>call av_next</code>, after-logic). Register global middleware with <code>global_middleware MyMiddleware</code> or attach per-group middleware in <code>route_group</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Middleware/ResponseTimer.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

global_middleware mw_response_timer

action_fn mw_response_timer
    call av_pal_clock_ns
    mov  r12, rax                      # start ns
    call av_next                       # invoke downstream middleware + controller
    call av_pal_clock_ns
    sub  rax, r12                      # elapsed ns
    cstr rdi, "X-Response-Time-Ns"
    mov  rsi, rax
    call av_resp_header_int
end_fn</pre>
      </div>

      <h2 id="cors-maintenance">CORS, Health Checks &amp; Maintenance Mode</h2>
      <ul>
        <li><strong>Built-in <code>GET /up</code>:</strong> Registered automatically for load-balancer health probes.</li>
        <li><strong>CORS (<code>CORS_ALLOWED_ORIGINS</code>, <code>CORS_ALLOWED_METHODS</code>):</strong> Handles preflight <code>OPTIONS</code> requests automatically.</li>
        <li><strong>Maintenance Mode:</strong> Run <code>anvil down --secret=bypass-token --retry=60</code> to return <code>503 Service Unavailable</code> with <code>Retry-After</code> (and cookie bypass via <code>/bypass-token</code>), then <code>anvil up</code> to resume.</li>
      </ul>
    `
  },
  {
    group: 'Core & HTTP',
    slug: 'requests',
    title: 'Requests, Bodies & JSON',
    lead: 'Zero-dependency parsing for JSON (RFC 8259 24/24 compliant), form-urlencoded, multipart file uploads, chunked transfer encoding, and raw binary streams.',
    html: `
      <h2 id="body-formats">Supported Request Body Formats</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Content-Type / Encoding</th><th>DSL / API</th><th>Capabilities</th></tr></thead>
          <tbody>
            <tr><td><code>application/json</code></td><td><code>json_input "key"</code>, <code>av_json_get</code>, <code>Dom.s</code></td><td>SIMD SSE2 scanning &amp; escaping; full RFC 8259 DOM passes official <code>validate-json.py</code> <strong>24/24</strong> (188 reject, 73 accept, 35 impl-defined).</td></tr>
            <tr><td><code>application/x-www-form-urlencoded</code></td><td><code>input "key"</code>, <code>av_input</code></td><td>Percent decoding, <code>+</code> decoding, HTML form method spoofing via <code>_method=PUT|PATCH|DELETE</code>.</td></tr>
            <tr><td><code>multipart/form-data</code></td><td><code>file_upload "avatar"</code>, <code>av_file</code></td><td>Streaming boundary parser returning <code>(data_ptr, data_len, filename, mime)</code>; magic-byte MIME sniffing.</td></tr>
            <tr><td><code>application/octet-stream</code> / raw</td><td><code>raw_body</code>, <code>av_body</code></td><td>Zero-copy pointer + byte length up to <code>MAX_BODY_SIZE</code> (demand-paged <code>mmap</code>).</td></tr>
            <tr><td><code>Transfer-Encoding: chunked</code></td><td>Automatic in <code>packages/http</code></td><td>RFC 9112 &sect;7.1 hex chunk decoding with strict CRLF validation and rejection of <code>TE + Content-Length</code> smuggling.</td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="json-dom">Strict RFC 8259 JSON &amp; Escaping</h2>
      <p>The core JSON builder uses 16-byte SSE2 vector scans (<code>av_out_json_str</code>) to copy clean spans directly and escape control bytes, quotes, and backslashes in hardware speed. Malformed UTF-8 surrogates, trailing commas, leading zeros, and unescaped control characters are rejected on strict DOM parse.</p>
    `
  },
  {
    group: 'Core & HTTP',
    slug: 'protocols',
    title: 'HTTP/1.1, HTTP/2, HTTP/3 & TLS 1.3',
    lead: 'Zero legacy compromises: full RFC 9110–9114 HTTP/1.1, HTTP/2 (h2/h2c), HTTP/3 over OpenSSL 3.5 QUICv1, strict TLS 1.3 Post-Quantum, and modern compression.',
    html: `
      <h2 id="standards-matrix">Implemented Internet Standards</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Standard</th><th>Feature</th><th>Verification</th></tr></thead>
          <tbody>
            <tr><td><strong>RFC 9110 / 9112</strong></td><td>HTTP/1.1 framing, smuggling rejection, duplicate/missing <code>Host</code>, CTL header rejection, <code>Expect: 100-continue</code>, <code>OPTIONS *</code>, <code>HEAD</code>, conditional <code>ETag</code>/<code>If-Match</code>/<code>If-None-Match</code>/<code>If-Modified-Since</code>/<code>If-Range</code>, suffix &amp; partial <code>Range</code>.</td><td><span class="badge ok">303/303 CI</span></td></tr>
            <tr><td><strong>RFC 9113 / 7541</strong></td><td>HTTP/2 binary framing (<code>h2</code> ALPN over TLS 1.3 &amp; <code>h2c</code> prior knowledge), 61-entry static HPACK table + Huffman decoder, multiplexed streams, gRPC trailers.</td><td><span class="badge ok">Verified CI</span></td></tr>
            <tr><td><strong>RFC 9000 / 9114 / 9204</strong></td><td>Native HTTP/3 over OpenSSL 3.5 QUICv1 + QPACK (<code>anvil serve:h3</code> and co-hosted UDP on <code>anvil serve:tls</code> with <code>Alt-Svc: h3</code>).</td><td><span class="badge ok">Verified CI</span></td></tr>
            <tr><td><strong>RFC 8446 / FIPS 203</strong></td><td>TLS 1.3 <strong>ONLY</strong> (TLS 1.0/1.1/1.2 rejected) + Post-Quantum Hybrid <code>X25519MLKEM768</code> + ECDSA P-256 + HSTS preload + COOP/CORP.</td><td><span class="badge ok">Verified CI</span></td></tr>
            <tr><td><strong>RFC 8878 / 7932 / 1952</strong></td><td><code>Accept-Encoding</code> q-value negotiation choosing <code>zstd</code> &gt; <code>br</code> &gt; <code>gzip</code> (HTML excluded by default for BREACH defense).</td><td><span class="badge ok">Verified CI</span></td></tr>
            <tr><td><strong>RFC 9457 / 9530 / 8297</strong></td><td><code>application/problem+json</code> error bodies, hardware SHA-NI <code>Repr-Digest: sha-256=:...:</code>, and <code>103 Early Hints</code>.</td><td><span class="badge ok">Verified CI</span></td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="tls-config">TLS 1.3 &amp; HTTP/3 Environment Variables</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env (HTTPS + HTTP/3)</button></div></div>
        <pre class="code-body">TLS_PORT=8443
TLS_CERT=storage/tls/cert.pem
TLS_KEY=storage/tls/key.pem
TLS_PQ_GROUPS=X25519MLKEM768:X25519
MAX_BODY_SIZE=67108864
WORKERS=4</pre>
      </div>
    `
  },
  {
    group: 'Data & Security',
    slug: 'validation',
    title: 'Validation & Localization',
    lead: '37 built-in declarative validation rules with custom rule hooks, automatic 422 JSON vs session-flash web errors, and multi-locale JSON translations.',
    html: `
      <h2 id="using-validation">Validating Requests</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Declarative Rules</button></div></div>
        <pre class="code-body">controller_fn RegisterController_store
    validate "name:required|string|max:120;email:required|email|unique:users,email;password:required|string|min:8|confirmed", .Lfail
    # Input is guaranteed valid here!
.Lfail:
end_fn</pre>
      </div>

      <h2 id="all-rules">All 37 Built-In Rules</h2>
      <p><code>required</code>, <code>nullable</code>, <code>string</code>, <code>integer</code>, <code>numeric</code>, <code>boolean</code>, <code>email</code>, <code>url</code>, <code>alpha</code>, <code>alpha_num</code>, <code>alpha_dash</code>, <code>min</code>, <code>max</code>, <code>between</code>, <code>size</code>, <code>in</code>, <code>not_in</code>, <code>confirmed</code>, <code>same</code>, <code>different</code>, <code>unique</code>, <code>exists</code>, <code>regex</code>, <code>starts_with</code>, <code>ends_with</code>, <code>date</code>, <code>before</code>, <code>after</code>, <code>ip</code>, <code>ipv4</code>, <code>uuid</code>, <code>json</code>, <code>file</code>, <code>image</code>, <code>mimes</code>, <code>gt</code>, <code>lt</code>.</p>

      <h2 id="localization">Localization (<code>packages/lang</code>)</h2>
      <p>Store translation dictionaries in <code>lang/en.json</code>, <code>lang/es.json</code>, etc. Placeholder substitution (such as <code>:seconds</code> or <code>:attribute</code>) is handled automatically. Switch session locale via <code>?lang=es</code> or <code>Accept-Language</code> using the locale middleware.</p>
    `
  },
  {
    group: 'Data & Security',
    slug: 'orm',
    title: 'Asmvel ORM & Multi-Database',
    lead: 'SQLite WAL, pure-assembly MySQL 8.4 (caching_sha2_password + RSA-OAEP), pure-assembly PostgreSQL (SCRAM-SHA-256), and Redis RESP2 with zero N+1 eager loading.',
    html: `
      <h2 id="drivers">Switching Database Drivers</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env Database Configuration</button></div></div>
        <pre class="code-body"># Choose: sqlite | mysql | pgsql
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=asmvel
DB_USERNAME=app
DB_PASSWORD=secret</pre>
      </div>
      <div class="callout tip">
        <div class="callout-title">Pure-Assembly Wire Protocols</div>
        The MySQL 8.4, PostgreSQL v3, and Redis RESP2 drivers are written in <strong>100% pure x86-64 assembly</strong> directly over TCP sockets—no <code>libmysqlclient</code>, <code>libpq</code>, or <code>hiredis</code> C libraries required!
      </div>

      <h2 id="models-relations">Models, Eager Loading &amp; Pagination</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Models/Chirp.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

model Author, "authors", fillable="username"
model Chirp,  "chirps",  fillable="text,author_id", soft_deletes=1, owner="author_id", per_page=50
belongs_to Chirp, "author", Author, "author_id"

controller_fn ChirpController_index
    respond_json
    query           Chirp
    mov             rbx, rax
    q_with          rbx, "author"      # executes 1 batched IN (...) query
    q_order_by      rbx, "id", 1
    q_paginate_json rbx, 50
end_fn</pre>
      </div>

      <h2 id="migrations">Migrations &amp; Seeders</h2>
      <p>Run <code>anvil migrate</code>, <code>anvil migrate:fresh --seed</code>, <code>anvil migrate:rollback</code>, or <code>anvil migrate:status</code>. Transactions (<code>av_db_begin</code>, <code>av_db_commit</code>, <code>av_db_rollback</code>) work identically across SQLite, MySQL, and PostgreSQL.</p>
    `
  },
  {
    group: 'Data & Security',
    slug: 'auth-crypto',
    title: 'Authentication, Security & Crypto',
    lead: 'Hardware-accelerated SHA-NI & AES-NI cryptography, RFC 9106 Argon2id default hashing, bcrypt, sessions, CSRF, gates, signed URLs, and API bearer tokens.',
    html: `
      <h2 id="password-hashing">Password Hashing (RFC 9106 Argon2id Default)</h2>
      <p><code>packages/crypto</code> defaults to <strong>Argon2id</strong> (<code>m=65536, t=4, p=1</code>, verified against all 3 RFC 9106 vectors) and also supports <strong>Argon2i</strong>, <strong>bcrypt (<code>$2y$</code>)</strong>, and <strong>PBKDF2-HMAC-SHA256</strong> via <code>HASH_DRIVER</code>. Login performs constant-time verification, burns equal work on unknown users to prevent timing enumeration, and transparently rehashes legacy hashes on login.</p>

      <h2 id="encryption">Authenticated Encryption &amp; Signed URLs</h2>
      <p>Run <code>anvil key:generate</code> to write a 32-byte cryptographically random <code>APP_KEY=base64:...</code> into <code>.env</code>. Payloads use AES-256-CBC (AES-NI) + HMAC-SHA256 with strict trailing-byte rejection. Signed URLs (<code>av_signed_url</code> / <code>av_verify_signed_url</code>) power email verification and temporary download links.</p>

      <h2 id="sessions-auth">Sessions, CSRF, Remember-Me &amp; Gates</h2>
      <ul>
        <li><strong>Session stores:</strong> <code>SESSION_DRIVER=database|redis</code> with automatic session-ID regeneration on login and <code>HttpOnly; SameSite=Lax</code> cookies.</li>
        <li><strong>CSRF Protection:</strong> Validates form <code>_token</code> or <code>X-CSRF-TOKEN</code> header on every state-changing web route (returns <code>419</code> on mismatch).</li>
        <li><strong>Authorization Gates:</strong> Register policies with <code>av_gate_define</code> and enforce them in controllers (<code>av_authorize</code>) or templates (<code>@can('delete-note')</code>).</li>
        <li><strong>Bearer API Tokens:</strong> Stored SHA-256 hashed in DB; validated in constant time by <code>av_mw_auth_token</code>.</li>
      </ul>
    `
  },
  {
    group: 'Views, Storage & Async',
    slug: 'views-inertia',
    title: 'AOT Templates & Inertia.js v1/v2',
    lead: 'Compile HTML templates straight into x86-64 machine code with our pure-assembly AOT compiler, or build React/Vue/Svelte SPAs with the built-in Inertia.js server protocol.',
    html: `
      <h2 id="templates-aot">Asmvel AOT Templates (<code>anvil view:cache</code>)</h2>
      <p>Templates live in <code>resources/views/**/*.html</code> and support layouts (<code>@extends</code>, <code>@section</code>, <code>@yield</code>, <code>@include</code>), control flow (<code>@if</code>/<code>@elseif</code>/<code>@else</code>, <code>@unless</code>, <code>@isset</code>, <code>@empty</code>, <code>@foreach</code>, <code>@forelse</code>), auth/gates (<code>@auth</code>, <code>@guest</code>, <code>@can</code>, <code>@cannot</code>), forms (<code>@csrf</code>, <code>@method</code>, <code>@checked</code>, <code>@selected</code>), escaping (<code>{{ expr }}</code> vs raw <code>{!! expr !!}</code>), and expressions (<code>??</code>, <code>?:</code>, ternary, <code>.</code>, arithmetic).</p>
      <p>Running <code>anvil view:cache</code> invokes our <strong>pure x86-64 assembly AOT compiler</strong> (<code>tools/anvil/viewc.s</code>), emitting native machine code directly into <code>build/app</code>—eliminating template parsing at request time.</p>

      <h2 id="inertia">Official Inertia.js v1/v2 Server Protocol</h2>
      <p><code>packages/inertia</code> implements the complete Inertia.js specification out of the box:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Inertia Controller</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

controller_fn DashboardController_show
    # Automatically negotiates:
    #  - Initial GET  -&gt; HTML5 &lt;div id="app" data-page="..."&gt;&lt;/div&gt; + Vary: X-Inertia
    #  - X-Inertia    -&gt; JSON Page Object + X-Inertia: true + Vary: X-Inertia
    #  - Stale ver    -&gt; 409 Conflict + X-Inertia-Location
    #  - Partial data -&gt; filters props to X-Inertia-Partial-Data
    #  - PUT/PATCH/DEL 302 redirect -&gt; converted to 303 See Other
    inertia_lit "Dashboard", "{\"user\":\"Alice\",\"tier\":\"bare-metal\"}"
end_fn</pre>
      </div>
    `
  },
  {
    group: 'Views, Storage & Async',
    slug: 'storage-s3',
    title: 'Storage & Native S3 / R2 Client',
    lead: 'Multi-disk storage (public, local, memory, s3) with XSS-safe content-sniffed extensions and a built-in pure-assembly AWS SigV4 S3 / Cloudflare R2 / MinIO client.',
    html: `
      <h2 id="disks">Configuring Storage Disks</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env (Cloudflare R2 / AWS S3 / Local)</button></div></div>
        <pre class="code-body">FILESYSTEM_DISK=s3            # public | local | memory | s3
FILESYSTEM_ROOT=storage/app   # custom root for local disk

AWS_ACCESS_KEY_ID=your-access-key
AWS_SECRET_ACCESS_KEY=your-secret-key
AWS_DEFAULT_REGION=auto
AWS_BUCKET=my-app-uploads
AWS_ENDPOINT=https://&lt;account-id&gt;.r2.cloudflarestorage.com</pre>
      </div>

      <h2 id="s3-usage">Reading &amp; Writing Files</h2>
      <p><code>packages/storage/s3.s</code> signs every <code>PUT</code>, <code>GET</code>, <code>HEAD</code>, and <code>DELETE</code> request using <strong>AWS Signature Version 4 (<code>AWS4-HMAC-SHA256</code>)</strong> with hardware SHA-NI and sends it over native OpenSSL 3.5 TLS 1.3:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">CLI &amp; Controller DSL</button></div></div>
        <pre class="code-body"># CLI:
$ anvil storage:put invoices/2026-01.json '{"paid":true}'
$ anvil storage:get invoices/2026-01.json
$ anvil storage:delete invoices/2026-01.json

# Controller:
storage_write r12, r13, r14, r15       # (key_p, key_l, data_p, data_l)
storage_get   r12, r13                 # returns (rax=data_p, rdx=data_l)</pre>
      </div>
      <div class="callout warn">
        <div class="callout-title">Built-In Stored-XSS Defense</div>
        Uploaded files derive their stored extension from magic-byte content sniffing (never trusting client filenames), and <code>/storage/</code> forces <code>Content-Disposition: attachment</code> for HTML, SVG, and JavaScript.
      </div>
    `
  },
  {
    group: 'Views, Storage & Async',
    slug: 'async-rpc',
    title: 'Queues, Events, Mail, Cache & RPC',
    lead: 'Background workers, scheduled tasks, sync/queued events, native SMTPS/STARTTLS mail, Redis RESP2 caching & rate limiting, JSON-RPC 2.0, and HTTP/2 gRPC.',
    html: `
      <h2 id="queues-events">Queues, Scheduler &amp; Events</h2>
      <p>Back queues with database or Redis (<code>QUEUE_CONNECTION=database|redis</code>). Run <code>anvil queue:work --queue=mail,default</code> to process jobs with exponential retry backoff and dead-letter tracking (<code>queue:failed</code>, <code>queue:retry</code>, <code>queue:forget</code>, <code>queue:flush</code>).</p>
      <p>Events (<code>packages/events</code>) support both synchronous <code>listener</code> and background <code>queued_listener</code> handlers registered in ELF linker sections.</p>

      <h2 id="mail">Native Mailer (Log, SMTP, SMTPS, STARTTLS)</h2>
      <p><code>packages/mail</code> encodes RFC 5322 quoted-printable HTML emails with CRLF header-injection checks and connects directly over plain SMTP, implicit TLS (<code>smtps</code>), or upgraded <code>starttls</code> using our native TLS 1.3 client with strict certificate verification.</p>

      <h2 id="rpc-grpc">JSON-RPC 2.0, Protobuf v3 &amp; HTTP/2 gRPC</h2>
      <p><code>packages/rpc</code> includes a pure-assembly Protocol Buffers v3 wire codec (varint, zigzag, length-delimited fields) and an HTTP/2 (<code>h2c</code>) gRPC server (<code>anvil serve:grpc</code>) measured at <strong>7,823.8 RPS</strong> (0.23 ms p50) executing real MySQL <code>JOIN</code>s:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">RPC &amp; gRPC Registration</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

rpc_method  "math.add",             RpcMath_add
grpc_method "/bench.Bench/GetItem", GrpcBench_getItem</pre>
      </div>
    `
  },
  {
    group: 'Cross-Platform, AI & Packages',
    slug: 'platforms-ai',
    title: 'Cross-Platform Runtime, AI & Packages',
    lead: 'Pure-assembly runtimes & anvil CLIs on all 7 OS/ISA targets, built-in AI diagnostics, 4 Agent Skills, direct GitHub packages, and self-documenting code.',
    html: `
      <h2 id="pal-targets">All 7 Pure-Assembly Targets (Live CI Verified)</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Target</th><th>Format / ABI</th><th>I/O &amp; Clock Engine</th><th>CI Verification</th></tr></thead>
          <tbody>
            <tr><td><code>linux-x86_64</code></td><td>ELF64 / SysV</td><td><code>epoll</code>, <code>sendfile</code>, Linux syscalls</td><td><span class="badge ok">Full 20-pkg + 303/303 tests</span></td></tr>
            <tr><td><code>linux-aarch64</code></td><td>ELF64 / AAPCS64</td><td><code>epoll</code>, <code>sendfile</code>, <code>svc #0</code></td><td><span class="badge ok">Live HTTP runtime + anvil (QEMU)</span></td></tr>
            <tr><td><code>linux-riscv64</code></td><td>ELF64 / LP64D</td><td><code>epoll</code>, <code>sendfile</code>, <code>ecall</code></td><td><span class="badge ok">Live HTTP runtime + anvil (QEMU)</span></td></tr>
            <tr><td><code>macos-arm64</code></td><td>Mach-O / AAPCS64</td><td><code>kqueue</code>, <code>libSystem</code>, Darwin monotonic</td><td><span class="badge ok">Live HTTP runtime + anvil (macos)</span></td></tr>
            <tr><td><code>macos-x86_64</code></td><td>Mach-O / SysV</td><td><code>kqueue</code>, <code>libSystem</code>, Darwin monotonic</td><td><span class="badge ok">Mach-O runtime + anvil (macos)</span></td></tr>
            <tr><td><code>windows-x86_64</code></td><td>PE-COFF / Win64</td><td><code>WSAPoll</code>, Winsock2, Win32 fs, <code>BCrypt</code></td><td><span class="badge ok">Live HTTP runtime + anvil.exe</span></td></tr>
            <tr><td><code>embedded</code></td><td>Freestanding</td><td>Weak HAL (lwIP/Zephyr/FreeRTOS)</td><td><span class="badge ok">59.5 KiB SRAM + freestanding HTTP</span></td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="packages-selfdoc">Direct GitHub Packages &amp; Self-Documenting Code</h2>
      <p>Install any community package directly from GitHub with optional <code>@tag</code> or <code>@branch</code> pinning—no central gatekeeper required:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Direct GitHub &amp; anvil doc</button></div></div>
        <pre class="code-body"># Install directly from GitHub:
$ anvil package:install github.com/owner/asmvel-stripe@v0.1.0

# Self-document assembly functions &amp; macros with ### comments:
### Compute HMAC-SHA256 webhook signature (rdi=secret, rsi=payload) -> rax=ok
.globl stripe_verify_webhook
action_fn stripe_verify_webhook
    ...
end_fn

# Generate docs/registry/docs/&lt;pkg&gt;.json natively in x86-64 assembly:
$ anvil doc
$ anvil doc storage</pre>
      </div>

      <h2 id="ai-diagnostics">AI-First Diagnostics &amp; Agent Skills</h2>
      <p>Run <code>anvil ai:diagnose --send</code> to redact all sensitive environment keys (<code>KEY</code>, <code>SECRET</code>, <code>PASS</code>, <code>TOKEN</code>, <code>AUTH</code>) and POST your active routes, DB driver, protocols, crash snapshot, and recent logs directly to <code>AI_API_URL</code> over native TLS 1.3. Install all 4 official Agent Skills into any coding agent with <code>anvil skill:install .agents/skills</code>.</p>
    `
  },
  {
    group: 'Cross-Platform, AI & Packages',
    slug: 'testing-specs',
    title: 'Testing Framework & Official Standards',
    lead: 'Write microsecond pure-assembly unit and in-process E2E HTTP tests with packages/testing, and run every public RFC & cryptographic vector suite in tests/specs/.',
    html: `
      <h2 id="native-testing">Pure-Assembly Testing Framework (<code>packages/testing</code>)</h2>
      <p>Place <code>.s</code> test files anywhere under <code>tests/</code> (e.g., <code>tests/Feature/ApiTest.s</code>, <code>tests/Unit/StandardsTest.s</code>). Production builds automatically omit <code>tests/</code>; running <code>anvil test</code> or <code>anvil test:unit</code> compiles your tests into <code>build/app</code> and executes every registered <code>test_case</code> in microseconds:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">tests/Feature/ApiTest.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

test_case "Feature/HTTP", "GET /api/health returns 200 JSON", test_api_health
test_fn test_api_health
    test_get_json "/api/health"
    assert_status 200
    assert_ctype  "application/json"
    assert_body_contains "\"framework\":\"asmvel\""
end_fn

test_case "Feature/Inertia", "X-Inertia header returns JSON page object", test_inertia_xhr
test_fn test_inertia_xhr
    test_header "X-Inertia", "true"
    test_get "/inertia-demo"
    assert_status 200
    assert_header_contains "X-Inertia: true"
    assert_body_contains "\"component\":"
end_fn</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Running Tests &amp; Filtering</button></div></div>
        <pre class="code-body">$ anvil test                        # Pure-assembly unit/E2E suite + 303 protocol/spec checks
$ anvil test:unit                   # Pure-assembly unit &amp; in-process E2E tests only (0 ms!)
$ anvil test:unit --filter=Inertia  # Filter by suite or test name substring
$ make test-specs                   # Run all public official RFC vector suites in tests/specs/</pre>
      </div>

      <h2 id="official-specs">Public Official Standards Suites (<code>tests/specs/</code>)</h2>
      <p>Every RFC, cryptographic vector, and protocol conformance check is checked directly into the repository under <a href="https://github.com/Jordan-Hall/asmvel/tree/master/tests/specs" target="_blank" rel="noopener" style="color:var(--red)"><code>tests/specs/</code></a> and executed on every push in GitHub Actions CI:</p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Official Spec</th><th>In-Repo Vector / Harness</th><th>Result</th></tr></thead>
          <tbody>
            <tr><td><strong>NIST FIPS 180-4 (SHA-256)</strong></td><td><code>examples/demo/tests/Unit/StandardsTest.s</code></td><td><span class="badge ok">PASS</span></td></tr>
            <tr><td><strong>RFC 9106 (Argon2d / i / id)</strong></td><td><code>tests/specs/vectors/rfc9106_argon2.txt</code></td><td><span class="badge ok">3/3 PASS</span></td></tr>
            <tr><td><strong>OpenBSD bcrypt</strong></td><td><code>tests/specs/vectors/openbsd_bcrypt.txt</code></td><td><span class="badge ok">3/3 PASS</span></td></tr>
            <tr><td><strong>RFC 8259 (JSONTestSuite)</strong></td><td><code>tests/specs/vectors/rfc8259_json.txt</code> + <code>validate-json.py</code></td><td><span class="badge ok">24/24 PASS</span></td></tr>
            <tr><td><strong>RFC 9110–9114 + TLS 1.3 PQ + S3 + Inertia</strong></td><td><code>examples/demo/tests/e2e.py</code></td><td><span class="badge ok">303/303 PASS</span></td></tr>
            <tr><td><strong>Official HttpArena</strong></td><td><code>benchmarks/http-arena/</code> (<code>./scripts/validate.sh asmvel</code>)</td><td><span class="badge ok">95/95 PASS</span></td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="conventional-commits">Conventional Commits v1.0.0 &amp; Release Standards</h2>
      <p>Asmvel enforces <a href="https://www.conventionalcommits.org/en/v1.0.0/" target="_blank" rel="noopener" style="color:var(--red)"><strong>Conventional Commits v1.0.0</strong></a> in both CI (<code>.github/workflows/commitlint.yml</code>) and a zero-dependency local Git hook (<code>tools/hooks/commit-msg</code>), paired with branch protection on <code>master</code> and automated multi-platform GitHub Releases:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Enable Conventional Commit Hook &amp; Format</button></div></div>
        <pre class="code-body"># Enable zero-dependency Conventional Commits v1.0.0 hook locally:
$ git config core.hooksPath tools/hooks

# Format: &lt;type&gt;[(scope)][!]: &lt;short summary&gt;
# Types:  feat | fix | perf | refactor | docs | test | build | ci | chore | style | revert
$ git commit -m "feat(gpu): add native CUDA PTX kernel launcher"
$ git commit -m "perf(http): vectorize header parsing with SSE2"
$ git commit -m "fix(tls)!: reject legacy TLS 1.2 connections"</pre>
      </div>
    `
  }
];
