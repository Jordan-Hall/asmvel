// Asmvel v0.6 Developer Documentation — calm, practical, developer-first reading flow.
window.ASMVEL_DOCS = [
  // ===================== GETTING STARTED =====================
  {
    group: 'Getting Started',
    slug: 'installation',
    title: 'Installation',
    lead: 'Install anvil in one command and build your first fast JSON API in under a minute.',
    html: `
      <h2 id="install-cli">Installing the Anvil CLI</h2>
      <p>Asmvel ships a standalone native <code>anvil</code> binary for every major platform. Run the installer for your operating system:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body"># Linux (x86-64, ARM64, RISC-V 64) &amp; macOS (Apple Silicon, Intel):
$ curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh

# Windows (PowerShell):
$ irm https://jordan-hall.github.io/asmvel/install.ps1 | iex

# Embedded (&lt;64 KiB SRAM):
$ curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh -s -- --target=embedded</pre>
      </div>

      <h2 id="first-api">Scaffold &amp; Run Your First JSON API</h2>
      <p>Create a complete project with routes, a controller, and passing pure-assembly unit tests in one command using <code>anvil new</code>, then start the live hot-reload server with <code>anvil dev</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Quick Start</button></div></div>
        <pre class="code-body">$ anvil doctor                       # verify as, ld, openssl, sqlite &amp; cross-compilers
$ anvil new my-api                   # scaffolds asmvel.packages, routes/, controllers/ &amp; tests/
$ cd my-api
$ anvil test:unit                    # 21 passed, 0 failed in 0 ms
$ anvil dev                          # live hot-reload server on :8000</pre>
      </div>
      <p>Every route file inside <code>routes/</code> uses clean, readable macros:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/api.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route "GET", "/hello/{name}", HelloController_show, "hello"

controller_fn HelloController_show
    param "name"                     # read {name} from the URL
    mov r12, rax                     # pointer
    mov r13, rdx                     # length

    respond_json
    json_obj
        json_field_lit "framework", "Asmvel"
        json_field_str "hello", r12, r13
    json_end
end_fn</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Test It</button></div></div>
        <pre class="code-body">$ curl http://127.0.0.1:8000/hello/Jordan
{"framework":"Asmvel","hello":"Jordan"}</pre>
      </div>

      <h2 id="demo-app">Running the Full Demo App</h2>
      <p>Want to explore authentication, SQLite/MySQL/Postgres models, S3 uploads, Inertia SPAs, GPU compute, and tests right away?</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Clone &amp; Run</button></div></div>
        <pre class="code-body">$ git clone --recurse-submodules https://github.com/Jordan-Hall/asmvel.git
$ cd asmvel &amp;&amp; make
$ cd examples/demo &amp;&amp; cp .env.example .env
$ ../../anvil key:generate
$ ../../anvil migrate --seed
$ ../../anvil serve</pre>
      </div>

      <div class="callout tip">
        <div class="callout-title">New to Assembly?</div>
        Take our free <a href="../learn/" style="color:var(--red);font-weight:600">10-lesson interactive Assembly &amp; Asmvel course</a> — it walks through registers, strings, routes, and databases visually with a live CPU simulator.
      </div>`
  },
  {
    group: 'Getting Started',
    slug: 'architecture',
    title: 'Directory Structure',
    lead: 'Where your routes, controllers, models, views, tests, and packages live — and how Asmvel keeps memory management automatic.',
    html: `
      <h2 id="folders">Application Folders</h2>
      <p>Asmvel discovers every <code>.s</code> file inside <code>app/</code> and <code>routes/</code> automatically, including nested subfolders like <code>app/Http/Controllers/Admin/</code>.</p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Folder / File</th><th>What goes here</th></tr></thead>
          <tbody>
            <tr><td><code>asmvel.packages</code></td><td>Which framework &amp; GitHub packages your app links.</td></tr>
            <tr><td><code>routes/</code></td><td>Route files (<code>web.s</code>, <code>api.s</code>, <code>rpc.s</code>).</td></tr>
            <tr><td><code>app/Http/Controllers/</code></td><td>Request handlers (supports any nested folders).</td></tr>
            <tr><td><code>app/Models/</code></td><td>Database models, fillable fields, and validation rules.</td></tr>
            <tr><td><code>resources/views/</code></td><td>HTML templates (<code>.av.html</code>).</td></tr>
            <tr><td><code>database/migrations/</code></td><td>SQL migration files run by <code>anvil migrate</code>.</td></tr>
            <tr><td><code>tests/</code></td><td>Native unit &amp; HTTP feature tests run by <code>anvil test:unit</code>.</td></tr>
          </tbody>
        </table>
      </div>

      <h2 id="memory">Automatic Per-Request Memory &amp; Static Checker (<code>anvil check</code>)</h2>
      <p>You never have to call <code>malloc</code> or <code>free</code> in your controllers. Each request runs inside a fast bump arena — any string or buffer allocated with <code>av_alloc</code> or <code>av_sb_*</code> is wiped cleanly in one instruction as soon as the response finishes.</p>
      <p>To help catch real native-assembly footguns before they crash or leak — with <strong>zero new syntax</strong> — run <code>anvil check</code> (best-effort static memory, stack, leak &amp; ABI analyzer; <em>not</em> a formal borrow checker like Rust):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Static Safety Checker</button></div></div>
        <pre class="code-body">$ anvil check --strict
  Asmvel Static Memory, Leak &amp; ABI Checker (anvil check)
  Best-effort native assembly analyzer (not a formal borrow checker)
  ------------------------------------------------------------------
  Checked 21 file(s): 0 error(s), 0 warning(s).

# Checks MEM001 (unbalanced push/pop &amp; sub/add rsp), MEM002 (raw malloc without free),
# MEM003 (unclosed SYS_open/SYS_socket), MEM004 (unbounded strcpy/strcat/sprintf/gets),
# MEM005 (unchecked [rax] after nullable calls), MEM006 (stack-pointer use-after-return),
# ABI001 (callee-saved clobber), ABI002 (16B stack alignment before call), DSL001.
$ anvil check --json app/            # structured JSON for VS Code / Neovim / Zed LSP</pre>
      </div>
      <p>At runtime, the framework core locks a <strong>4 KiB hardware <code>PROT_NONE</code> guard page</strong> immediately after the bump arena (<code>av_mem_harden_init</code>), checks a 64-bit tail canary on every reset (<code>av_arena_verify</code>), rejects wraparound allocation sizes, and provides bounds-checked <code>av_slice_copy_safe</code>.</p>
      <p><strong>IDE Plugins &amp; Language Server:</strong> Download pre-built <code>asmvel-vscode-*.vsix</code> (VS Code / Cursor / Windsurf: <code>code --install-extension asmvel-vscode-*.vsix</code>), <code>asmvel-neovim-lsp-*.tar.gz</code>, and <code>asmvel-zed-*.tar.gz</code> directly from <a href="https://github.com/Jordan-Hall/asmvel/releases/latest" target="_blank" rel="noopener">GitHub Releases</a> (or the CI <code>ide-plugins</code> artifact) for live inline squiggles, offline hover docs for 823+ macros/symbols, and autocomplete.</p>

      <h2 id="zero-bloat">Tiny Dead-Stripped Binaries</h2>
      <p>Only the packages listed in <code>asmvel.packages</code> and the functions you actually call are linked into <code>build/app</code>. A typical API compiles to <strong>95–150 KiB</strong> and starts in under a millisecond.</p>`
  },
  {
    group: 'Getting Started',
    slug: 'anvil-cli',
    title: 'Anvil CLI',
    lead: 'Build, serve, scaffold controllers and tests, manage packages, and run diagnostics from one native CLI.',
    html: `
      <h2 id="everyday">Everyday Commands</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Core Workflow</button></div></div>
        <pre class="code-body">$ anvil new my-saas --starter=api    # starters: api, fullstack, inertia, grpc, surreal
$ anvil dev                          # watch .s / .av.html files and hot-reload server
$ anvil check [--strict] [--json]    # static stack, leak, SQLi &amp; ABI checker (MEM001-MEM008)
$ anvil doctor                       # check GNU as, ld, SQLite, OpenSSL, codecs &amp; lockfile
$ anvil build [--debug]              # dead-stripped ELF (or --debug with DWARF for gdb/lldb)
$ anvil serve                        # HTTP/1.1 + h2c (epoll / SERVER_ENGINE=io_uring + sendfile)
$ anvil serve:tls                    # TLS 1.3 PQ + HTTP/2 + HTTP/3 QUIC (SIGHUP reload + SNI)
$ anvil test:unit                    # run native pure-assembly unit &amp; HTTP tests
$ anvil migrate                      # run database migrations
$ anvil route:list                   # print every registered route
$ anvil gpu:info                     # inspect CPU SIMD + NVIDIA CUDA / AMD ROCm GPU</pre>
      </div>

      <h2 id="targets-profiles">Target Packages &amp; Small Build Profiles</h2>
      <p>Keep binaries ultra-small by linking only the active <code>pal-&lt;target&gt;</code> package or compiling with a compact static-RAM profile:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Target &amp; Profile Builds</button></div></div>
        <pre class="code-body">$ anvil target:list                  # inspect all 14 installable pal-&lt;target&gt; packages
$ anvil build --target=linux-aarch64 # ARM64 prefork CRUD + Auth production server
$ anvil build --target=macos-arm64   # Apple Silicon Mach-O production server
$ anvil build --target=windows-x86_64# Windows x64 PE-COFF production server
$ anvil build --target=wasm32        # 853-byte pure WebAssembly 1.0 module
$ anvil build --profile=tiny         # 7.6 KiB static SRAM (AV_TINY=1)
$ anvil build --profile=embedded     # 59.5 KiB static SRAM (AV_EMBEDDED=1)</pre>
      </div>

      <h2 id="generators">Code Generators</h2>
      <p>Generate boilerplate files cleanly — nested paths like <code>Admin/UserController</code> are created automatically:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Scaffolding</button></div></div>
        <pre class="code-body">$ anvil make:controller Admin/UserController
$ anvil make:model Post
$ anvil make:migration create_posts_table
$ anvil make:test UserApiTest
$ anvil make:job SendInvoice
$ anvil make:command CleanupLogs</pre>
      </div>

      <h2 id="packages">Packages, Lockfile &amp; Community PR Registry</h2>
      <p>Install official modules, pull packages straight from GitHub tags, or submit your own package to the official registry via PR (<code>docs/registry/community.json</code>):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Package Manager</button></div></div>
        <pre class="code-body">$ anvil package:add surreal          # enable an official package (e.g. surreal, storage, gpu)
$ anvil package:install github.com/owner/pkg@v1.0.0
$ anvil package:lock                 # generate reproducible anvil.lock
$ anvil package:search surreal       # search the hosted registry
$ anvil doc surreal                  # view package docs right in terminal</pre>
      </div>`
  },

  // ===================== THE BASICS =====================
  {
    group: 'The Basics',
    slug: 'routing',
    title: 'Routing & Middleware',
    lead: 'Register HTTP routes, capture URL parameters, group endpoints with middleware, and inspect your route table.',
    html: `
      <h2 id="basic-routes">Basic Routes</h2>
      <p>Declare routes anywhere in <code>routes/</code> using the <code>route</code> macro. The fourth argument is an optional route name for URL generation.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/api.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route "GET",    "/api/posts",      PostController_index,   "posts.index"
route "POST",   "/api/posts",      PostController_store,   "posts.store"
route "GET",    "/api/posts/{id}", PostController_show,    "posts.show"
route "PUT",    "/api/posts/{id}", PostController_update,  "posts.update"
route "DELETE", "/api/posts/{id}", PostController_destroy, "posts.destroy"</pre>
      </div>

      <h2 id="route-params">Reading Route Parameters</h2>
      <p>Use <code>param "id"</code> inside your controller to read dynamic URL segments:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">PostController_show</button></div></div>
        <pre class="code-body">controller_fn PostController_show
    param "id"                       # rax = string pointer, rdx = length
    mov r12, rax
    mov r13, rdx

    respond_json
    json_obj
        json_field_str "post_id", r12, r13
    json_end
end_fn</pre>
      </div>

      <h2 id="groups">Route Groups &amp; Middleware</h2>
      <p>Share a URL prefix and middleware across multiple routes with <code>route_group</code>. Groups can be nested as deeply as you like:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Nested Groups</button></div></div>
        <pre class="code-body">route_group "/api/v1", av_mw_api_throttle
    route "GET", "/status", StatusController_index, "api.status"

    route_group "/admin", av_mw_api_auth
        route "GET", "/users", Admin_UserController_index, "admin.users"
    end_group
end_group</pre>
      </div>`
  },
  {
    group: 'The Basics',
    slug: 'requests',
    title: 'Requests & Responses',
    lead: 'Read JSON bodies, form fields, query parameters, headers, and uploaded files — and send JSON, errors, redirects, or live SSE streams.',
    html: `
      <h2 id="reading-input">Reading Request Input</h2>
      <p><code>json_input</code> works seamlessly whether the client sends <code>application/json</code>, <code>application/x-www-form-urlencoded</code>, <code>multipart/form-data</code>, or query strings.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Reading Fields, Headers &amp; Files</button></div></div>
        <pre class="code-body">controller_fn ProfileController_update
    json_input "display_name"        # rax = ptr, rdx = len
    mov r12, rax
    mov r13, rdx

    req_header "X-Request-Id"        # read any HTTP header
    file_upload "avatar"             # read multipart file bytes

    respond_status 200
    respond_json
    json_obj
        json_field_str "updated", r12, r13
        json_field_bool "ok", 1
    json_end
end_fn</pre>
      </div>

      <h2 id="errors">Returning Errors</h2>
      <p>Use <code>problem_abort</code> to stop execution and return a clean JSON error (or RFC 9457 <code>application/problem+json</code> when the client requests it):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Structured Error</button></div></div>
        <pre class="code-body">problem_abort 404, "Invoice not found"</pre>
      </div>

      <h2 id="sse">Server-Sent Events &amp; Early Hints</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Live Event Stream</button></div></div>
        <pre class="code-body">controller_fn FeedController_stream
    sse_begin
    sse_event "message", "{\"text\":\"Connected\"}"
end_fn</pre>
      </div>`
  },
  {
    group: 'The Basics',
    slug: 'validation',
    title: 'Validation',
    lead: 'Validate incoming requests with readable pipe-separated rules and automatic 422 JSON or form error responses.',
    html: `
      <h2 id="validating">Validating Requests</h2>
      <p>Call <code>validate</code> at the start of your controller. If validation fails, Asmvel sends a <code>422 Unprocessable Entity</code> JSON payload (or redirects back with flash errors for web forms) automatically.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">RegisterController_store</button></div></div>
        <pre class="code-body">controller_fn RegisterController_store
    validate "name:required|string|max:100;email:required|email|unique:users,email;password:required|min:8|confirmed"
    test eax, eax
    jz .Ldone                        # error response already sent

    # Safe to create user here
.Ldone:
end_fn</pre>
      </div>

      <h2 id="rules">Common Rules</h2>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Rule</th><th>Example</th><th>Purpose</th></tr></thead>
          <tbody>
            <tr><td><code>required</code> / <code>nullable</code></td><td><code>title:required</code></td><td>Field must be present and non-empty</td></tr>
            <tr><td><code>string</code> / <code>integer</code> / <code>boolean</code></td><td><code>age:integer|min:18</code></td><td>Type and range checking</td></tr>
            <tr><td><code>email</code> / <code>url</code></td><td><code>email:required|email</code></td><td>Valid email or HTTP(S) URL</td></tr>
            <tr><td><code>min:N</code> / <code>max:N</code></td><td><code>password:min:8|max:72</code></td><td>Min/max length or numeric bound</td></tr>
            <tr><td><code>unique:table,col</code></td><td><code>email:unique:users,email</code></td><td>Verifies uniqueness in the database</td></tr>
            <tr><td><code>image</code></td><td><code>avatar:image|max:1024</code></td><td>Inspects real PNG/JPEG/GIF/WebP magic bytes</td></tr>
          </tbody>
        </table>
      </div>`
  },
  {
    group: 'The Basics',
    slug: 'views-inertia',
    title: 'Views & Inertia SPAs',
    lead: 'Render server-side HTML templates compiled to native machine code, or build modern React, Vue, and Svelte single-page apps with Inertia.js v2.',
    html: `
      <h2 id="templates">HTML Templates</h2>
      <p>Templates live in <code>resources/views/</code> with automatic XSS escaping on <code>{{ ... }}</code>, layouts, conditionals, and loops:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">resources/views/welcome.av.html</button></div></div>
        <pre class="code-body">@extends('layouts.app')
@section('title', 'Home')

@section('content')
    &lt;h1&gt;Hello, {{ $name ?? 'World' }}!&lt;/h1&gt;
    @if($logged_in)
        &lt;a href="/dashboard"&gt;Go to Dashboard&lt;/a&gt;
    @endif
@endsection</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Render &amp; Compile AOT</button></div></div>
        <pre class="code-body">controller_fn HomeController_index
    view_var "name", "Jordan"
    render "welcome"
end_fn

# Compile templates directly to native machine code for production:
$ anvil view:cache</pre>
      </div>

      <h2 id="inertia">Inertia.js v2 Single-Page Apps</h2>
      <p>Use <code>inertia_lit</code> (or <code>inertia</code> for dynamic JSON props) to power React, Vue, or Svelte frontends without building a separate REST API:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">DashboardController_index</button></div></div>
        <pre class="code-body">route "GET", "/dashboard", DashboardController_index, "dashboard"

controller_fn DashboardController_index
    inertia_lit "Dashboard", "{\"user\":\"Alice\",\"unread\":3}"
end_fn</pre>
      </div>`
  },

  // ===================== DATABASE & STORAGE =====================
  {
    group: 'Database & Storage',
    slug: 'orm',
    title: 'Databases, Multi-Tenancy & SurrealDB v2/v3/v4',
    lead: 'Use SQLite, MySQL 8.4, PostgreSQL, and SurrealDB v2/v3/v4 simultaneously — with dynamic runtime multi-tenant connections (no .env lock-in), CBOR v2, GraphQL, native DB features, and optional ORM macros.',
    html: `
      <h2 id="multi-tenant">Dynamic Multi-Connection &amp; Multi-Tenant SaaS (No .env Lock-In)</h2>
      <p>Production SaaS apps rarely rely on a single <code>.env</code> database. Asmvel lets you register up to 32 named SQL connections (SQLite, MySQL 8.4, PostgreSQL) and switch at runtime in O(1) — or route per-request to a tenant DSN dynamically computed from a JWT or subdomain:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Multi-DB &amp; Per-Tenant Routing</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

# Register multiple databases at boot or on demand (zero .env required!)
db_register "primary",   "pgsql",  "postgres://app:secret@pg-primary:5432/saas"
db_register "replica",   "mysql",  "mysql://reader:secret@my-read1:3306/analytics"
db_register "tenant_42", "sqlite", "storage/tenants/42.sqlite"

controller_fn TenantDashboard_show
    # Switch between named connections cleanly in the same request:
    db_use "tenant_42"               # O(1) cached sqlite3* handle swap
    respond_json
    db_raw_json "SELECT id, name, plan FROM projects ORDER BY id DESC"

    # Or connect dynamically to a runtime tenant DSN in registers (r12=driver, r13=dsn):
    # db_use_dynamic r12, r13

    db_use "default"                 # restore .env default when needed
end_fn</pre>
      </div>

      <h2 id="models">Optional ORM Macros &amp; Paginated Queries</h2>
      <p>The ORM is completely optional — pair declarative models with eager loading and pagination, or drop straight to native SQL / SurrealQL whenever you want full engine power:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Models/Post.s &amp; PostController_index</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

model Post, "posts", \\
    fillable="title,body", \\
    soft_deletes=1, \\
    owner="user_id", \\
    rules="title:required|string|max:255;body:required|string"

controller_fn PostController_index
    respond_json
    q_for Post                       # works identically on SQLite, MySQL 8.4 &amp; PostgreSQL
    mov r12, rax
    q_with r12, "author"             # batched IN (...) eager load (zero N+1)
    q_latest r12                     # ORDER BY id DESC
    q_paginate_json r12, 15          # reads ?page=N automatically
end_fn</pre>
      </div>

      <h2 id="sqlite">1. SQLite (WAL, Nested Savepoints, CTEs, JSON1 &amp; FTS5)</h2>
      <p>SQLite opens in WAL mode with <code>foreign_keys=ON</code> automatically. Use nested savepoints and stream native CTEs, JSON1 <code>json_extract()</code>, or FTS5 full-text queries straight to JSON:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">SQLite Native Power</button></div></div>
        <pre class="code-body">db_use "tenant_42"
db_savepoint "sp_billing"
cstr rdi, "INSERT INTO invoices (meta) VALUES ('{\\"plan\\":\\"pro\\",\\"cents\\":4900}')"
call av_db_exec
# Roll back nested step if needed: db_rollback_to "sp_billing"
db_release "sp_billing"

respond_json
db_raw_json "WITH top AS (SELECT id, json_extract(meta, '$.plan') AS plan, json_extract(meta, '$.cents') AS cents FROM invoices) SELECT * FROM top"</pre>
      </div>

      <h2 id="mysql">2. MySQL 8.4 (Pure-Assembly Wire Protocol v10 + FULLTEXT)</h2>
      <p>Native pure-assembly MySQL 8.4 client supporting <code>caching_sha2_password</code>, RSA-OAEP, persistent per-worker sockets, batched ORM relations, and native FULLTEXT search:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">MySQL 8.4 Example</button></div></div>
        <pre class="code-body">db_register "catalog", "mysql", "mysql://app:pass@127.0.0.1:3306/shop"
db_use "catalog"

respond_json
db_raw_json "SELECT id, title, MATCH(title, body) AGAINST('assembly' IN NATURAL LANGUAGE MODE) AS score FROM articles ORDER BY score DESC LIMIT 20"</pre>
      </div>

      <h2 id="pgsql">3. PostgreSQL (SCRAM-SHA-256, JSONB, pgvector &amp; RETURNING *)</h2>
      <p>Native pure-assembly PostgreSQL wire v3 driver with SCRAM-SHA-256 authentication, extended queries, JSONB operators, <code>RETURNING *</code>, and <code>pgvector</code> cosine similarity:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">PostgreSQL JSONB &amp; pgvector</button></div></div>
        <pre class="code-body">db_register "vectors", "pgsql", "postgres://app:pass@127.0.0.1:5432/ai_prod"
db_use "vectors"

respond_json
# JSONB path query + pgvector &lt;=&gt; cosine nearest-neighbor search:
db_raw_json "SELECT id, meta-&gt;&gt;'title' AS title, embedding &lt;=&gt; '[0.12,0.88,0.04]' AS dist FROM docs WHERE meta @&gt; '{\\"published\\":true}' ORDER BY dist LIMIT 10"</pre>
      </div>

      <h2 id="surrealdb">4. SurrealDB v2, v3 &amp; v4 (CBOR v2, GraphQL, DEFINE API, Graph, Vector HNSW &amp; Multi-Tenant)</h2>
      <p>Add <code>surreal</code> to <code>asmvel.packages</code> for the full native pure-assembly <strong>SurrealDB v2 / v3 / v4</strong> SDK: JSON-RPC &amp; binary <strong>CBOR v2</strong> (strict v4 Tags 8/12/14, rejecting deprecated Tags 0/9/13), <strong>GraphQL</strong> (<code>/graphql</code>), custom <strong><code>DEFINE API</code></strong> routes, client-side transactions (<code>begin</code>/<code>commit</code>/<code>cancel</code>), <code>/ready</code>, Graph <code>RELATE</code>, HNSW Vector KNN, BM25 FTS, Live Queries, and v4 native PostgreSQL/MySQL wire compatibility:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">SurrealDB v2 / v3 / v4 Full SDK</button></div></div>
        <pre class="code-body"># Select protocol version (2, 3, or 4) &amp; register multiple clusters (zero .env needed!)
surreal_protocol 4
surreal_register "eu_graph", "https://eu.surreal.cloud:443", "acme_eu", "prod", "eyJ..."
surreal_use_conn "eu_graph"

# v3/v4 Readiness, GraphQL, DEFINE API &amp; Client-Side Transactions
surreal_ready
surreal_graphql "{ posts { id title } }", "{\\"limit\\":10}"
surreal_api     "GET", "/v1/orders"
surreal_begin                        # commit with surreal_commit r12 / surreal_cancel r12

# Document CRUD + RFC 6902 Patch + Graph + Vector HNSW + BM25 + Live
surreal_create        "person:alice", "{\\"name\\":\\"Alice\\",\\"role\\":\\"founder\\"}"
surreal_patch         "person:alice", "[{\\"op\\":\\"replace\\",\\"path\\":\\"/role\\",\\"value\\":\\"ceo\\"}]"
surreal_relate        "person:alice", "follows", "person:bob", "{\\"since\\":2026}"
surreal_vector_search "docs", "embedding", "[0.1,0.9,0.2]", 5, "cosine"
surreal_fts           "articles", "body", "assembly"
surreal_live          "orders"

# SurrealDB v4 Native PostgreSQL / MySQL Wire Compatibility works directly too:
# db_register "surreal_sql", "pgsql", "postgres://root:root@127.0.0.1:5432/prod"</pre>
      </div>`
  },
  {
    group: 'Database & Storage',
    slug: 'storage-s3',
    title: 'Multi-Uploads, Dynamic Disks & S3 / R2',
    lead: 'Handle single or multi-file multipart uploads and route files dynamically across local folders, memory disks, Amazon S3, and Cloudflare R2 without relying on a single .env.',
    html: `
      <h2 id="uploading">Single &amp; Multiple File Uploads</h2>
      <p>Read a single upload with <code>file_upload</code>, or loop over any number of uploaded files in one multipart request (e.g. <code>attachments[]</code> or all uploaded files) using <code>file_count</code> and <code>file_at</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">MultiUploadController_store</button></div></div>
        <pre class="code-body">controller_fn MultiUploadController_store
    file_count "attachments"         # rax = number of uploaded files (or omit field for ALL)
    mov r12, rax
    xor r13d, r13d                   # i = 0
.Lnext_file:
    cmp r13, r12
    jae .Ldone
    file_at "attachments", r13       # rax = PART_* struct (PART_DATA, PART_FILENAME, PART_CTYPE)
    mov rdi, [rax + PART_DATA]       # file bytes pointer
    mov rsi, [rax + PART_DATA + 8]   # file byte length
    # store to currently active disk (local, S3, R2, or memory)
    inc r13
    jmp .Lnext_file
.Ldone:
    respond_status 201
    respond_json
    json_obj
        json_field_int "uploaded_count", r12
    json_end
end_fn</pre>
      </div>

      <h2 id="dynamic-disks">Dynamic Multi-Disk &amp; Multi-Bucket Storage (Zero .env Lock-In)</h2>
      <p>Register multiple storage disks at runtime — local folders, isolated memory disks, multiple AWS S3 buckets, and per-tenant Cloudflare R2 buckets — and switch between them on the fly:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Multi-Tenant Storage Disks</button></div></div>
        <pre class="code-body"># Register local &amp; cloud buckets dynamically in code (no single .env limit!)
storage_register_disk "invoices",  "local", "storage/tenants/acme/invoices"
storage_register_disk "tenant_r2", "s3",    "acme-media-bucket"

# Attach custom Cloudflare R2 / MinIO / S3 endpoint + credentials to that named disk:
cstr rdi, "tenant_r2"
cstr rsi, "https://&lt;account-id&gt;.r2.cloudflarestorage.com"
cstr rdx, "auto"
cstr rcx, "R2_ACCESS_KEY_ID"
cstr r8,  "R2_SECRET_ACCESS_KEY"
call av_storage_disk_s3_config

# Write to local disk, then upload directly to tenant R2 bucket:
storage_use_disk "invoices"
storage_write r14, r15, r12, r13

storage_use_disk "tenant_r2"
storage_write r14, r15, r12, r13

storage_use_disk "default"           # restore .env default disk</pre>
      </div>`
  },
  {
    group: 'Database & Storage',
    slug: 'cache-redis',
    title: 'Cache & Redis',
    lead: 'Cache slow queries with automatic expiration (TTL), rate-limit APIs, and connect natively to Redis.',
    html: `
      <h2 id="caching">Reading &amp; Writing Cache</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Cache Example</button></div></div>
        <pre class="code-body">strlit rdi, rsi, "home:stats"
call av_cache_get                    # rax = cached ptr (or 0 on miss), rdx = len
test rax, rax
jnz .Lhit

strlit rdi, rsi, "home:stats"
strlit rdx, rcx, "{\"users\":1024}"
mov r8d, 60                          # expire after 60 seconds
call av_cache_put</pre>
      </div>

      <h2 id="redis-config">Using Redis</h2>
      <p>Point cache, sessions, and queues at Redis with zero code changes:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env</button></div></div>
        <pre class="code-body">REDIS_HOST=127.0.0.1
REDIS_PORT=6379
CACHE_STORE=redis
SESSION_DRIVER=redis
QUEUE_CONNECTION=redis</pre>
      </div>`
  },

  // ===================== SECURITY & ASYNC =====================
  {
    group: 'Security & Async',
    slug: 'auth-crypto',
    title: 'Authentication & Security',
    lead: 'Protect web routes with sessions, secure APIs with Bearer tokens, define permission gates, and hash passwords with Argon2id or bcrypt.',
    html: `
      <h2 id="protecting">Protecting Routes</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Session &amp; Bearer Token Middleware</button></div></div>
        <pre class="code-body"># Redirects guests to /login
route_group "", av_mw_web, av_mw_auth
    route "GET", "/dashboard", DashboardController_index, "dashboard"
end_group

# Returns 401 JSON without a valid Bearer token
route_group "/api", av_mw_api_auth
    route "GET", "/me", ApiController_me, "api.me"
end_group</pre>
      </div>

      <h2 id="gates">Permission Gates</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Authorization Check</button></div></div>
        <pre class="code-body">gate "edit-post", can_edit_post

action_fn can_edit_post
    mov r12, rdi                     # post.user_id
    call av_auth_id                  # logged-in user id
    cmp rax, r12
    sete al
    movzx eax, al                    # 1 = allowed, 0 = 403 Forbidden
end_fn</pre>
      </div>

      <h2 id="crypto-cli">Keys, Hashing &amp; Signed URLs</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil key:generate                 # creates 32-byte AES-256 APP_KEY
$ anvil hash:make "my-password"      # Argon2id (or bcrypt)
$ anvil token:create 1 "cli-token"   # issue an API Bearer token</pre>
      </div>`
  },
  {
    group: 'Security & Async',
    slug: 'async-rpc',
    title: 'Queues, Events & Mail',
    lead: 'Run slow tasks in background workers, decouple features with events, and send HTML emails over SMTP/STARTTLS.',
    html: `
      <h2 id="jobs">Background Jobs</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Jobs/SendInvoice.s</button></div></div>
        <pre class="code-body">job "send-invoice", Job_send_invoice

action_fn Job_send_invoice
    log_info "Invoice sent in background"
    xor eax, eax                     # 0 = done, non-zero = retry
end_fn

# Dispatch from any controller:
cstr rdi, "send-invoice"
strlit rsi, rdx, "{\"id\":99}"
call av_job_dispatch</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Worker CLI</button></div></div>
        <pre class="code-body">$ anvil queue:work --queue=default,emails
$ anvil queue:failed
$ anvil queue:retry all</pre>
      </div>

      <h2 id="events-mail">Events &amp; Email</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Listeners &amp; Mail</button></div></div>
        <pre class="code-body">listen "user.registered", SendWelcomeListener

action_fn SendWelcomeListener
    view_var "name", "Alice"
    strlit rdi, rsi, "alice@example.com"
    cstr rdx, "Welcome!"
    cstr rcx, "emails.welcome"
    call av_mail_view
    xor eax, eax
end_fn</pre>
      </div>`
  },
  {
    group: 'Security & Async',
    slug: 'protocols',
    title: 'HTTPS, HTTP/3 & gRPC',
    lead: 'Serve Post-Quantum TLS 1.3, HTTP/2, HTTP/3 over QUIC, JSON-RPC 2.0, and HTTP/2 gRPC straight from your app binary.',
    html: `
      <h2 id="https">One-Command HTTPS + HTTP/2 + HTTP/3 + Live SIGHUP Cert Reload &amp; Multi-Domain SNI</h2>
      <p>Point <code>.env</code> at your certificate and run <code>anvil serve:tls</code> — no Nginx or Caddy required. Send <code>kill -HUP &lt;pid&gt;</code> to rotate TLS certificates with zero downtime, or register per-domain virtual host certificates with <code>av_tls_register_sni</code>. Set <code>SERVER_TIMING=true</code> for W3C <code>Server-Timing</code> headers and <code>SERVER_ENGINE=io_uring</code> to enable Linux <code>io_uring</code> (with automatic <code>epoll</code> fallback):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env &amp; Terminal</button></div></div>
        <pre class="code-body">TLS_PORT=8443
TLS_CERT=storage/tls/cert.pem
TLS_KEY=storage/tls/key.pem
SERVER_TIMING=true                   # emit W3C Server-Timing: app;dur=&lt;ms&gt;
SERVER_ENGINE=io_uring               # optional Linux io_uring with automatic epoll fallback

$ anvil serve:tls                    # serves HTTPS HTTP/1.1 + HTTP/2 + HTTP/3 QUIC
$ kill -HUP &lt;pid&gt;                    # zero-downtime live certificate reload across all workers
$ curl -k --http3-only https://127.0.0.1:8443/api/health</pre>
      </div>

      <h2 id="grpc">JSON-RPC 2.0 &amp; HTTP/2 gRPC</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/rpc.s</button></div></div>
        <pre class="code-body">route "POST", "/rpc", av_rpc_dispatch, "rpc"
rpc_method  "app.ping",             Rpc_ping
grpc_method "/catalog.Catalog/Ping", Grpc_ping

# Start HTTP/2 gRPC server:
$ anvil serve:grpc</pre>
      </div>`
  },

  // ===================== HARDWARE, AI & TESTING =====================
  {
    group: 'Hardware, AI & Testing',
    slug: 'testing-specs',
    title: 'Testing & Official Specs',
    lead: 'Write fast in-process unit and HTTP tests with anvil test:unit, backed by official upstream Git submodules for JSONTestSuite (318/318), Argon2, and HPACK.',
    html: `
      <h2 id="writing-tests">Writing Feature &amp; Unit Tests</h2>
      <p>Generate a test with <code>anvil make:test UserApiTest</code> and run it in milliseconds:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">tests/Feature/UserApiTest.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

test_case "Feature/Users", "POST /api/users returns 201", test_create_user
test_fn test_create_user
    test_header "Authorization", "Bearer my-token"
    test_post_json "/api/users", "{\"name\":\"Alice\"}"
    assert_status 201
    assert_ctype "application/json"
    assert_json_has "created"
    assert_body_contains "Alice"
end_fn</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Run Tests</button></div></div>
        <pre class="code-body">$ anvil test:unit                    # 60+ native pure-assembly unit &amp; feature tests
$ anvil test:unit --filter=Users     # run matching tests only
$ make test-abi                      # verify frozen v1.0 public ABI (174 macros, 557 av_* symbols)
$ make test-specs                    # runs official upstream submodules (318+ vectors)
$ make test-fuzz                     # 5-wave HTTP/1.1 smuggling, JSON &amp; 1,000-stream fuzz gate</pre>
      </div>

      <h2 id="upstream-submodules">Official Upstream Standards Submodules &amp; Frozen v1.0 ABI</h2>
      <p>Rather than maintaining copied vectors, <code>tests/specs/upstream/</code> pins the actual upstream standards repositories as Git submodules, paired with our frozen v1.0 SemVer ABI gate (<code>tests/specs/abi-v1.json</code>) and 5-wave security fuzzer:</p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Suite / Repository</th><th>Standard / Gate</th><th>Result</th></tr></thead>
          <tbody>
            <tr><td><code>nst/JSONTestSuite</code></td><td>RFC 8259 JSON Parsing (all 318 files)</td><td><span class="badge ok">318 / 318 PASS</span></td></tr>
            <tr><td><code>P-H-C/phc-winner-argon2</code></td><td>RFC 9106 Argon2d / i / id KATs</td><td><span class="badge ok">3 / 3 PASS</span></td></tr>
            <tr><td><code>http2jp/hpack-test-case</code></td><td>RFC 7541 HPACK + Huffman wire</td><td><span class="badge ok">PASS</span></td></tr>
            <tr><td><code>tests/specs/fuzz_http.py</code></td><td>15 HTTP/1.1 smuggling vectors + 1,000 TCP fuzz streams + SIGTERM drain</td><td><span class="badge ok">5 / 5 WAVES PASS</span></td></tr>
            <tr><td><code>tests/specs/check_abi_v1.py</code></td><td>Frozen v1.0 Public ABI (174 macros, 62 constants, 557 <code>av_*</code> symbols)</td><td><span class="badge ok">LOCKED v1.0</span></td></tr>
          </tbody>
        </table>
      </div>`
  },
  {
    group: 'Hardware, AI & Testing',
    slug: 'platforms-gpu',
    title: 'GPU Compute & All-CPU Targets',
    lead: 'Accelerate math on NVIDIA CUDA, AMD ROCm/HIP, Intel Level Zero, and FMA3/AVX2/AVX-512 SIMD — and deploy across 10 CPU/OS targets.',
    html: `
      <h2 id="gpu-compute">Auto CPU &amp; GPU Scaling (Full Server Spec)</h2>
      <p>By default, Asmvel automatically scales to <strong>100% of your server&rsquo;s hardware</strong>: <code>SERVER_WORKERS=auto</code> / <code>APP_WORKERS=auto</code> detects all available logical CPU cores (Linux x86-64/ARM64, macOS Apple Silicon) while respecting container CPU masks, and <code>GPU_BACKEND=auto</code> probes NVIDIA CUDA PTX, AMD ROCm/HIP, Intel Level Zero, Vulkan, OpenCL, and AVX-512F/FMA3/AVX2/SSE2 SIMD:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil gpu:info
  CPU Model      : 13th Gen Intel(R) Core(TM) i7-13850HX
  CPU Cores Auto : 28 logical cores (SERVER_WORKERS=auto)
  Active Backend : cuda
  GPU Device     : NVIDIA RTX 2000 Ada Generation Laptop GPU
  CPU SIMD Caps  : SSE2 AES-NI AVX2 FMA3 SHA-NI
  CUDA PTX Test  : PASS (av_vec_add_f32 executed on NVIDIA GPU)</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Auto GPU + SIMD Compute Dispatch</button></div></div>
        <pre class="code-body"># Auto-dispatches to physical GPU VRAM when available (n &gt;= 256), else AVX-512/FMA3/AVX2/SSE2:
gpu_auto_vec_add r12, r13, r14, 4096

# Or target NVIDIA CUDA PTX / AMD ROCm HSACO explicitly:
call av_gpu_cuda_vec_add_f32
call av_gpu_rocm_launch_hsaco</pre>
      </div>

      <h2 id="all-cpus">All 14 Installable Target Packages (pal-&lt;target&gt;)</h2>
      <p>Every build links only its active target package via <code>anvil build --target=&lt;t&gt; [--profile=tiny|embedded]</code>:</p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Capability Tier</th><th>Target Packages</th><th>What Ships</th></tr></thead>
          <tbody>
            <tr><td><strong>Full 23-Pkg Production Server</strong></td><td><code>pal-linux-x86_64</code></td><td>HTTP/1.1–3 QUIC, TLS 1.3, SQLite/MySQL/PgSQL/SurrealDB, Multi-Tenant DB &amp; S3/R2, Inertia v2, CUDA/ROCm</td></tr>
            <tr><td><strong>Production Multi-Route Servers</strong></td><td><code>pal-linux-aarch64</code>, <code>pal-macos-arm64</code>, <code>pal-windows-x86_64</code></td><td>Prefork <code>APP_WORKERS</code> pool, <code>SO_REUSEPORT</code>, JSON CRUD (<code>GET/POST/PUT/DELETE</code>), Bearer Auth guard, CORS, RFC 9457 404, <code>/up</code>, <code>/metrics</code></td></tr>
            <tr><td><strong>Keep-Alive Microservices + PAL</strong></td><td><code>pal-linux-riscv64</code>, <code>pal-linux-armhf</code>, <code>pal-linux-ppc64le</code>, <code>pal-linux-s390x</code>, <code>pal-macos-x86_64</code></td><td>Standalone HTTP/1.1 Keep-Alive runtimes + OS PALs (verified live in CI)</td></tr>
            <tr><td><strong>Edge Wasm &amp; 8/32-Bit MCUs</strong></td><td><code>pal-wasm32</code>, <code>pal-embedded</code>, <code>pal-cortex-m</code>, <code>pal-riscv32</code>, <code>pal-avr</code></td><td>853 B Wasm32, 7.6 KiB <code>AV_TINY=1</code> SRAM, 428 B Arduino Uno Flash / 32 B SRAM</td></tr>
          </tbody>
        </table>
      </div>
      <div class="callout tip">
        <div class="callout-title">Standalone x86-64 &rarr; WebAssembly Sandbox</div>
        Want to compile &amp; run arbitrary x86-64 Linux assembly directly in any browser with real Linux syscalls and export standalone <code>.wasm</code> or offline <code>.html</code>? Try the <a href="../playground/" style="color:var(--red);font-weight:600">Standalone Assembly &rarr; WebAssembly Playground &rarr;</a>
      </div>`
  },
  {
    group: 'Hardware, AI & Testing',
    slug: 'platforms-ai',
    title: 'AI Diagnostics & Skills',
    lead: 'Collect secret-scrubbed diagnostic reports with one command, send them straight to your AI provider, and install coding agent skills.',
    html: `
      <h2 id="diagnose">AI Diagnostics</h2>
      <p>Asmvel automatically strips every secret (<code>APP_KEY</code>, passwords, API keys, tokens) before printing or sending crash reports, logs, routes, and system metadata:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil ai:diagnose                  # inspect safe report locally
$ anvil ai:diagnose --json           # structured JSON for coding agents
$ anvil ai:diagnose --send           # send to OpenAI, Anthropic, or Ollama</pre>
      </div>

      <h2 id="skills">Installing Coding Agent Skills</h2>
      <p>Teach Claude Code, Codex, Cursor, or Antigravity every Asmvel macro and convention in one command:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Install Skills</button></div></div>
        <pre class="code-body">$ anvil skill:list
$ anvil skill:install .agents/skills</pre>
      </div>`
  },
  {
    group: 'Hardware, AI & Testing',
    slug: 'telemetry-otel',
    title: 'OpenTelemetry & Prometheus',
    lead: 'Standards-compliant W3C Trace Context (traceparent), OTLP/HTTP JSON traces/metrics/logs over HTTP & TLS 1.3, and built-in Prometheus /metrics in pure assembly.',
    html: `
      <h2 id="otel-setup">Zero-Config W3C Trace Context, Auto DB/Surreal Spans &amp; Prometheus /metrics</h2>
      <p>Add <code>telemetry</code> to <code>asmvel.packages</code>. Every HTTP request automatically parses incoming W3C <code>traceparent</code> headers (rejecting all-zero IDs per W3C spec), generates cryptographic 128-bit trace IDs and 64-bit span IDs, propagates <code>traceparent</code> on responses, automatically records SQL &amp; SurrealDB child spans (zero overhead when <code>telemetry</code> is not linked), records latency histograms, and exposes <code>GET /metrics</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil package:add telemetry
$ anvil otel:status
$ curl -i http://127.0.0.1:8000/metrics
# TYPE asmvel_http_requests_total counter
# TYPE asmvel_http_request_duration_ms histogram
# TYPE asmvel_db_queries_total counter
# TYPE asmvel_surreal_queries_total counter
# TYPE asmvel_cpu_cores gauge</pre>
      </div>

      <h2 id="otel-spans">Custom Spans, Counters &amp; OTLP/HTTP Export</h2>
      <p>Set <code>OTEL_EXPORTER_OTLP_ENDPOINT</code> (e.g. OpenTelemetry Collector, Jaeger, Grafana Tempo, Honeycomb, Datadog, or Axiom) to stream OTLP/HTTP JSON v1.3 traces, metrics, and trace-correlated logs:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">OrderController_store &amp; .env</button></div></div>
        <pre class="code-body">controller_fn OrderController_store
    otel_span_begin "orders.charge_card"
    otel_counter_inc
    otel_log "INFO", "Order charged cleanly"
    otel_span_end
    respond_status 201
end_fn

# .env (optional — local spans &amp; /metrics work with zero config)
# OTEL_SERVICE_NAME=orders-api
# OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4318</pre>
      </div>`
  }
];
