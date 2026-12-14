// Asmvel v0.4 Developer Documentation — calm, practical, Laravel-inspired reading flow.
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

      <h2 id="first-api">Your First JSON API</h2>
      <p>Every Asmvel app starts with two files: <code>asmvel.packages</code> (the features you want) and a route file inside <code>routes/</code>.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">asmvel.packages</button></div></div>
        <pre class="code-body">framework_git = https://github.com/Jordan-Hall/asmvel.git
packages = pal core http console</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/web.s</button></div></div>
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
      <p>Now sync packages, start the server, and send a request:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Run &amp; Test</button></div></div>
        <pre class="code-body">$ anvil package:sync
$ anvil serve
$ curl http://127.0.0.1:8000/hello/Jordan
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

      <h2 id="memory">Automatic Per-Request Memory</h2>
      <p>You never have to call <code>malloc</code> or <code>free</code> in your controllers. Each request runs inside a fast bump arena — any string or buffer allocated with <code>av_alloc</code> or <code>av_sb_*</code> is wiped cleanly in one instruction as soon as the response finishes.</p>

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
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Most Used Commands</button></div></div>
        <pre class="code-body">$ anvil build                        # compile into build/app
$ anvil serve                        # start HTTP/1.1 + HTTP/2 (h2c) server
$ anvil serve:tls                    # start HTTPS + HTTP/2 + HTTP/3 QUIC
$ anvil test:unit                    # run native pure-assembly tests
$ anvil migrate                      # run database migrations
$ anvil route:list                   # print every registered route
$ anvil gpu:info                     # inspect CPU SIMD + NVIDIA/AMD GPU</pre>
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

      <h2 id="packages">Packages &amp; Lockfile</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Package Manager</button></div></div>
        <pre class="code-body">$ anvil package:add storage          # enable an official package
$ anvil package:install github.com/owner/pkg@v0.4.0
$ anvil package:lock                 # generate reproducible anvil.lock
$ anvil package:search gpu           # search the hosted registry
$ anvil doc http                     # view package docs right in terminal</pre>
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
    title: 'Models & Queries',
    lead: 'Define models with soft deletes and validation rules, query with pagination, and switch between SQLite, MySQL, and PostgreSQL with one .env change.',
    html: `
      <h2 id="models">Defining a Model</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Models/Post.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

model Post, "posts", \
    fillable="title,body", \
    soft_deletes=1, \
    owner="user_id", \
    rules="title:required|string|max:255;body:required|string"</pre>
      </div>

      <h2 id="querying">Querying &amp; Paginating</h2>
      <p>Use <code>q_for</code> to query any model and stream paginated JSON directly to the response:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">PostController_index</button></div></div>
        <pre class="code-body">controller_fn PostController_index
    respond_json
    q_for Post                       # starts query on Post (excludes soft-deleted rows)
    mov r12, rax
    q_latest r12                     # ORDER BY id DESC
    q_paginate_json r12, 15          # reads ?page=N automatically
end_fn</pre>
      </div>

      <h2 id="drivers">SQLite, MySQL &amp; PostgreSQL</h2>
      <p>Change <code>DB_CONNECTION</code> in <code>.env</code> — your models and controllers stay 100% identical:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env</button></div></div>
        <pre class="code-body">DB_CONNECTION=sqlite                 # sqlite | mysql | pgsql
DB_DATABASE=database/app.sqlite</pre>
      </div>`
  },
  {
    group: 'Database & Storage',
    slug: 'storage-s3',
    title: 'File Storage & S3',
    lead: 'Read, write, and delete files using one API across local folders, public uploads, memory, and Amazon S3 / Cloudflare R2.',
    html: `
      <h2 id="uploading">Handling Uploads</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">AvatarController_upload</button></div></div>
        <pre class="code-body">controller_fn AvatarController_upload
    file_upload "avatar"             # rax = file bytes, rdx = size
    mov r12, rax
    mov r13, rdx

    strlit r14, r15, "avatars/user-1.png"
    storage_write r14, r15, r12, r13

    respond_status 201
    respond_json
    json_obj
        json_field_lit "stored", "avatars/user-1.png"
    json_end
end_fn</pre>
      </div>

      <h2 id="s3-config">Switching to S3 or Cloudflare R2</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env</button></div></div>
        <pre class="code-body">FILESYSTEM_DISK=s3                   # local | public | memory | s3
S3_BUCKET=my-uploads
S3_REGION=us-east-1
S3_ENDPOINT=https://s3.amazonaws.com
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...</pre>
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
      <h2 id="https">One-Command HTTPS + HTTP/2 + HTTP/3</h2>
      <p>Point <code>.env</code> at your certificate and run <code>anvil serve:tls</code> — no Nginx or Caddy required:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env &amp; Terminal</button></div></div>
        <pre class="code-body">TLS_PORT=8443
TLS_CERT=storage/tls/cert.pem
TLS_KEY=storage/tls/key.pem

$ anvil serve:tls                    # serves HTTPS HTTP/1.1 + HTTP/2 + HTTP/3 QUIC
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
        <pre class="code-body">$ anvil test:unit                    # fast in-process suite
$ anvil test:unit --filter=Users     # run matching tests only
$ make test-specs                    # runs official upstream submodules (318+ vectors)</pre>
      </div>

      <h2 id="upstream-submodules">Official Upstream Standards Submodules</h2>
      <p>Rather than maintaining copied vectors, <code>tests/specs/upstream/</code> pins the actual upstream standards repositories as Git submodules:</p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Upstream Repository</th><th>Standard</th><th>Result</th></tr></thead>
          <tbody>
            <tr><td><code>nst/JSONTestSuite</code></td><td>RFC 8259 JSON Parsing (all 318 files)</td><td><span class="badge ok">318 / 318 PASS</span></td></tr>
            <tr><td><code>P-H-C/phc-winner-argon2</code></td><td>RFC 9106 Argon2d / i / id KATs</td><td><span class="badge ok">3 / 3 PASS</span></td></tr>
            <tr><td><code>http2jp/hpack-test-case</code></td><td>RFC 7541 HPACK + Huffman wire</td><td><span class="badge ok">PASS</span></td></tr>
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
      <h2 id="gpu-compute">NVIDIA CUDA, AMD ROCm/HIP &amp; CPU SIMD</h2>
      <p>Inspect your CPU brand, SIMD instruction sets, and run a live GPU self-test with <code>anvil gpu:info</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil gpu:info
  CPU Model      : 13th Gen Intel(R) Core(TM) i7-13850HX
  Active Backend : cuda
  GPU Device     : NVIDIA RTX 2000 Ada Generation Laptop GPU
  CPU SIMD Caps  : SSE2 AES-NI AVX2 FMA3 SHA-NI
  CUDA PTX Test  : PASS (av_vec_add_f32 executed on NVIDIA GPU)</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Calling SIMD, CUDA PTX &amp; AMD ROCm/HIP</button></div></div>
        <pre class="code-body"># Automatic FMA3 / AVX2 (256-bit) / SSE2 on AMD &amp; Intel CPUs:
call av_gpu_vec_add_f32

# Execute directly on NVIDIA GPU VRAM (PTX 6.5):
call av_gpu_cuda_vec_add_f32

# Execute directly on AMD GPU (ROCm/HIP HSACO):
call av_gpu_rocm_launch_hsaco</pre>
      </div>

      <h2 id="all-cpus">All 10 CPU &amp; OS Targets</h2>
      <p>List targets anytime with <code>anvil target:list</code> and cross-target with <code>ASMVEL_TARGET</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Cross-Platform Targets</button></div></div>
        <pre class="code-body">$ anvil target:list
# linux-x86_64 | linux-aarch64 | linux-riscv64 | linux-armhf
# linux-ppc64le | linux-s390x | macos-arm64 | macos-x86_64
# windows-x86_64 | embedded (&lt;64 KiB SRAM)</pre>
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
  }
];
