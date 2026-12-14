// Developer-friendly, practical guides for ALL 22 Asmvel packages.
// Every page starts with plain-English explanations and real, copy-pasteable code
// before showing the auto-hydrated API reference from ../registry/docs/<pkg>.json.
window.ASMVEL_PKG_GUIDES = {
  http: {
    group: 'HTTP & Web Packages',
    title: 'asmvel/http — Routes, JSON & Middleware',
    lead: 'Define routes, read JSON or form input, send responses, add middleware, and stream Server-Sent Events with clean macros.',
    html: `
      <h2 id="quick-start">Quick Start: Your First JSON API</h2>
      <p>Register routes with <code>route</code> and write handlers with <code>controller_fn</code> / <code>end_fn</code>. You don't need to build HTTP headers or escape JSON by hand.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Http/Controllers/UserController.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route "GET",  "/api/users/{id}", UserController_show,  "users.show"
route "POST", "/api/users",      UserController_store, "users.store"

# GET /api/users/42 -> {"id":"42","status":"active"}
controller_fn UserController_show
    param "id"                       # rax = pointer, rdx = length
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
    json_input "name"                # works for JSON, form, or query params
    mov r12, rax
    mov r13, rdx

    respond_status 201
    respond_json
    json_obj
        json_field_str "created", r12, r13
    json_end
end_fn</pre>
      </div>
      <h2 id="groups">Grouping Routes &amp; Middleware</h2>
      <p>Wrap related routes inside <code>route_group</code> to share a URL prefix and middleware (like auth or rate limiting):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/api.s</button></div></div>
        <pre class="code-body">route_group "/api/v1", av_mw_api_throttle
    route "GET",    "/posts",      PostController_index,   "posts.index"
    route "POST",   "/posts",      PostController_store,   "posts.store"
    route "DELETE", "/posts/{id}", PostController_destroy, "posts.destroy"
end_group</pre>
      </div>
      <h2 id="errors-sse">Errors &amp; Server-Sent Events</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Abort &amp; Live Streams</button></div></div>
        <pre class="code-body"># Return 404 JSON (automatically uses RFC 9457 Problem Details when requested)
problem_abort 404, "User not found"

# Stream real-time updates to browsers
controller_fn LiveController_events
    sse_begin
    sse_event "ping", "{\"ok\":true}"
end_fn</pre>
      </div>
      <h2 id="config">Configuration (.env)</h2>
      <div class="table-wrap"><table><thead><tr><th>Key</th><th>Default</th><th>What it controls</th></tr></thead><tbody>
        <tr><td><code>APP_PORT</code></td><td><code>8000</code></td><td>Port for HTTP/1.1 and HTTP/2 (<code>h2c</code>)</td></tr>
        <tr><td><code>WORKERS</code></td><td>CPU count</td><td>Number of worker processes</td></tr>
        <tr><td><code>MAX_BODY_SIZE</code></td><td><code>67108864</code></td><td>Max upload / request body size in bytes</td></tr>
        <tr><td><code>CORS_ALLOWED_ORIGINS</code></td><td><em>off</em></td><td>Allowed browser origins (e.g. <code>*</code> or <code>https://app.com</code>)</td></tr>
      </tbody></table></div>`
  },
  database: {
    group: 'Data & Storage Packages',
    title: 'asmvel/database — Models, Queries & Migrations',
    lead: 'Define models, run paginated queries, apply SQL migrations, and switch between SQLite, MySQL, and PostgreSQL with one .env line.',
    html: `
      <h2 id="quick-start">Quick Start: Define a Model &amp; Paginate It</h2>
      <p>Declare your table, fillable columns, soft deletes, and validation rules in one macro:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Models/Post.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

model Post, "posts", \
    fillable="title,body", \
    soft_deletes=1, \
    owner="user_id", \
    rules="title:required|string|max:255;body:required|string"</pre>
      </div>
      <p>Now query and return paginated JSON from your controller (handles <code>?page=1</code> automatically):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Http/Controllers/PostController.s</button></div></div>
        <pre class="code-body">controller_fn PostController_index
    respond_json
    q_for Post                       # start a query on Post
    mov r12, rax
    q_latest r12                     # newest first
    q_paginate_json r12, 15          # 15 items per page
end_fn</pre>
      </div>
      <h2 id="raw-sql">Running Safe Parameterized SQL</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Bound Query Example</button></div></div>
        <pre class="code-body">action_fn count_published
    sub rsp, 32
    strlit r12, r13, "published"
    bind_slot rsp, 0, r12, r13
    db_value "SELECT COUNT(*) FROM posts WHERE status = ?", rsp, 1
    add rsp, 32                      # rax = count string, rdx = len
end_fn</pre>
      </div>
      <h2 id="config">Switching Databases (.env) &amp; Migrations</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env &amp; CLI</button></div></div>
        <pre class="code-body"># Pick any driver without changing your application code:
DB_CONNECTION=sqlite                 # sqlite | mysql | pgsql
DB_DATABASE=database/app.sqlite

$ anvil make:migration create_posts_table
$ anvil migrate
$ anvil migrate:status</pre>
      </div>`
  },
  auth: {
    group: 'Security & Accounts Packages',
    title: 'asmvel/auth — Login, Tokens & Permissions',
    lead: 'Protect web pages with sessions or APIs with Bearer tokens, hash passwords with Argon2id/bcrypt, and authorize actions with gates.',
    html: `
      <h2 id="quick-start">Quick Start: Protect Routes</h2>
      <p>Attach <code>av_mw_auth</code> (for browser sessions) or <code>av_mw_api_auth</code> (for Bearer tokens) to a route group:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/web.s &amp; routes/api.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

# Redirects guests to /login automatically
route_group "", av_mw_web, av_mw_auth
    route "GET", "/dashboard", DashboardController_index, "dashboard"
end_group

# Returns 401 JSON if Authorization: Bearer &lt;token&gt; is missing
route_group "/api", av_mw_api_auth
    route "GET", "/me", ApiController_me, "api.me"
end_group

controller_fn ApiController_me
    call av_auth_id                  # rax = logged-in user ID
    mov r12, rax
    respond_json
    json_obj
        json_field_int "user_id", r12
    json_end
end_fn</pre>
      </div>
      <h2 id="gates">Permission Gates</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Ownership Check</button></div></div>
        <pre class="code-body">gate "edit-post", can_edit_post

action_fn can_edit_post
    mov r12, rdi                     # post.user_id
    call av_auth_id                  # current user id
    cmp rax, r12
    sete al                          # 1 = allowed, 0 = forbidden
    movzx eax, al
end_fn</pre>
      </div>
      <h2 id="cli">CLI Commands</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil token:create 1 "mobile-app"
$ anvil hash:make "my-password"</pre>
      </div>`
  },
  validation: {
    group: 'HTTP & Web Packages',
    title: 'asmvel/validation — Request Validation Rules',
    lead: 'Check incoming JSON, forms, and uploaded files with readable rules like required|email|max:255 and automatic 422 error responses.',
    html: `
      <h2 id="quick-start">Quick Start: Validate Before Saving</h2>
      <p>Call <code>validate</code> at the start of your controller. If any rule fails, Asmvel sends a clean <code>422</code> JSON error (or redirects with flash errors for HTML forms) automatically:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Http/Controllers/RegisterController.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

controller_fn RegisterController_store
    validate "name:required|string|max:100;email:required|email|unique:users,email;password:required|min:8|confirmed"
    test eax, eax
    jz .Ldone                        # 422 error already sent!

    json_input "email"               # safe to use validated fields
    # ... insert user ...
.Ldone:
end_fn</pre>
      </div>
      <h2 id="rules">Most Used Rules</h2>
      <div class="table-wrap"><table><thead><tr><th>Rule</th><th>Example</th><th>Checks</th></tr></thead><tbody>
        <tr><td><code>required</code> / <code>nullable</code></td><td><code>title:required</code></td><td>Must exist and be non-empty</td></tr>
        <tr><td><code>string</code> / <code>integer</code> / <code>numeric</code></td><td><code>age:integer|min:18</code></td><td>Value type and range</td></tr>
        <tr><td><code>email</code> / <code>url</code></td><td><code>email:required|email</code></td><td>Valid email or HTTP(S) URL</td></tr>
        <tr><td><code>min:N</code> / <code>max:N</code></td><td><code>password:min:8|max:72</code></td><td>Length or numeric bounds</td></tr>
        <tr><td><code>unique:tbl,col</code> / <code>exists:tbl,col</code></td><td><code>email:unique:users,email</code></td><td>Checks live database table</td></tr>
        <tr><td><code>image</code></td><td><code>avatar:image|max:1024</code></td><td>Real PNG/JPEG/GIF/WebP file bytes</td></tr>
      </tbody></table></div>`
  },
  view: {
    group: 'HTTP & Web Packages',
    title: 'asmvel/view — HTML Templates & AOT Caching',
    lead: 'Build HTML pages with layouts, conditionals, loops, automatic XSS escaping, and one-command compilation to native machine code.',
    html: `
      <h2 id="quick-start">Quick Start: Layout + Page + Controller</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">resources/views/welcome.av.html</button></div></div>
        <pre class="code-body">@extends('layouts.app')
@section('title', 'Welcome')

@section('content')
    &lt;h1&gt;Hello, {{ $name ?? 'World' }}!&lt;/h1&gt;

    @if($is_admin)
        &lt;a href="/admin"&gt;Open Admin Panel&lt;/a&gt;
    @endif
@endsection</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Controller &amp; Production Caching</button></div></div>
        <pre class="code-body">controller_fn HomeController_index
    view_var "name", "Jordan"
    render "welcome"
end_fn

# Compile all templates to native machine code for production:
$ anvil view:cache
$ anvil view:clear</pre>
      </div>`
  },
  inertia: {
    group: 'HTTP & Web Packages',
    title: 'asmvel/inertia — React, Vue & Svelte SPAs',
    lead: 'Build single-page frontends with React, Vue, or Svelte directly from your Asmvel routes — no separate REST API needed.',
    html: `
      <h2 id="quick-start">Quick Start: Return an Inertia Component</h2>
      <p>Use <code>inertia_lit</code> (or <code>inertia</code> for dynamic JSON). First visits get a full HTML page; link clicks with <code>X-Inertia: true</code> get fast JSON updates automatically.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Http/Controllers/DashboardController.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route "GET", "/dashboard", DashboardController_index, "dashboard"

controller_fn DashboardController_index
    inertia_lit "Dashboard", "{\"user\":\"Alice\",\"notifications\":3}"
end_fn</pre>
      </div>
      <h2 id="config">Configuration (.env)</h2>
      <div class="table-wrap"><table><thead><tr><th>Key</th><th>Default</th><th>Purpose</th></tr></thead><tbody>
        <tr><td><code>INERTIA_VERSION</code></td><td><code>1</code></td><td>Asset version hash (triggers 409 client reload on deploy)</td></tr>
        <tr><td><code>INERTIA_ENTRY</code></td><td><code>/js/app.js</code></td><td>Frontend bundle loaded in the HTML shell</td></tr>
      </tbody></table></div>`
  },
  storage: {
    group: 'Data & Storage Packages',
    title: 'asmvel/storage — Local Disk & S3 / R2 Client',
    lead: 'Upload, read, check, and delete files using one simple API that works seamlessly with local disk, public uploads, memory, and Amazon S3 / Cloudflare R2.',
    html: `
      <h2 id="quick-start">Quick Start: Handle a File Upload</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Http/Controllers/AvatarController.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

controller_fn AvatarController_upload
    file_upload "avatar"             # rax = file bytes, rdx = size
    mov r12, rax
    mov r13, rdx

    strlit r14, r15, "avatars/profile.png"
    storage_write r14, r15, r12, r13

    respond_status 201
    respond_json
    json_obj
        json_field_lit "path", "avatars/profile.png"
    json_end
end_fn</pre>
      </div>
      <h2 id="config">Switch Between Local Disk &amp; S3 / R2 (.env)</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env</button></div></div>
        <pre class="code-body"># Development (local folder):
FILESYSTEM_DISK=public
FILESYSTEM_ROOT=storage/app

# Production (Amazon S3 / Cloudflare R2 / MinIO):
# FILESYSTEM_DISK=s3
# S3_BUCKET=my-uploads
# S3_REGION=us-east-1
# S3_ENDPOINT=https://s3.amazonaws.com
# AWS_ACCESS_KEY_ID=...
# AWS_SECRET_ACCESS_KEY=...</pre>
      </div>`
  },
  testing: {
    group: 'Tooling, GPU & AI Packages',
    title: 'asmvel/testing — Built-In Unit & HTTP Tests',
    lead: 'Write fast unit tests and full HTTP API tests right in your project — executes in-process in milliseconds via anvil test:unit.',
    html: `
      <h2 id="quick-start">Quick Start: Test Your Endpoints</h2>
      <p>Scaffold a test with <code>anvil make:test UserApiTest</code> and run it with <code>anvil test:unit</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">tests/Feature/UserApiTest.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

test_case "Feature/Users", "GET /api/health returns 200 OK", test_health
test_fn test_health
    test_get_json "/api/health"
    assert_status 200
    assert_ctype "application/json"
    assert_json_has "status"
end_fn

test_case "Feature/Users", "POST /api/users creates a record", test_create
test_fn test_create
    test_header "Authorization", "Bearer my-token"
    test_post_json "/api/users", "{\"name\":\"Alice\"}"
    assert_status 201
    assert_body_contains "Alice"
end_fn</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Run Tests</button></div></div>
        <pre class="code-body">$ anvil test:unit                    # fast in-process suite
$ anvil test:unit --filter=Users     # run matching tests only
$ anvil make:test BillingTest        # generate a new test file</pre>
      </div>`
  },
  gpu: {
    group: 'Tooling, GPU & AI Packages',
    title: 'asmvel/gpu — NVIDIA CUDA, AMD ROCm, Intel Xe & SIMD',
    lead: 'Run vector math and compute kernels on NVIDIA GPUs (CUDA PTX), AMD GPUs (ROCm/HIP HSACO), Intel Arc/Xe (Level Zero), Vulkan, OpenCL, or AMD/Intel CPU FMA3/AVX2/AVX-512 SIMD.',
    html: `
      <h2 id="quick-start">Quick Start: Probe CPU, GPU &amp; SIMD Hardware</h2>
      <p>Run <code>anvil gpu:info</code> to inspect your exact AMD/Intel CPU model, SIMD instruction sets, and run a live GPU self-test (NVIDIA CUDA PTX or AMD ROCm/HIP VRAM round-trip):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil gpu:info
  CPU Model      : 13th Gen Intel(R) Core(TM) i7-13850HX   # or AMD Ryzen / EPYC
  Active Backend : cuda                                     # or rocm / level-zero / vulkan / opencl
  GPU Device     : NVIDIA RTX 2000 Ada Generation Laptop GPU
  CPU SIMD Caps  : SSE2 AES-NI AVX2 FMA3 SHA-NI             # + AVX-512F on AMD Zen 4/5 &amp; Intel Xeon
  CUDA PTX Test  : PASS (av_vec_add_f32 executed on NVIDIA GPU)</pre>
      </div>
      <h2 id="examples">Run Compute on NVIDIA, AMD, or CPU SIMD</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">NVIDIA CUDA PTX, AMD ROCm/HIP &amp; FMA3/AVX2</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

action_fn run_compute
    # 1) CPU hardware SIMD (auto-uses FMA3 / 256-bit AVX2 / SSE2 on AMD &amp; Intel CPUs):
    mov rdi, r12                     # dst float*
    mov rsi, r13                     # a   float*
    mov rdx, r14                     # b   float*
    mov rcx, 1024
    call av_gpu_vec_add_f32

    # 2) NVIDIA GPU via embedded PTX 6.5 (libcuda.so.1 / nvcuda.dll):
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, 1024
    call av_gpu_cuda_vec_add_f32

    # 3) AMD GPU via ROCm/HIP HSACO (libamdhip64.so / amdhip64.dll):
    lea rdi, [rip + my_hsaco_bin]
    cstr rsi, "vec_add_kernel"
    mov edx, 4                       # grid_x
    mov ecx, 256                     # block_x
    lea r8,  [rsp + 16]              # kernelParams**
    call av_gpu_rocm_launch_hsaco
end_fn</pre>
      </div>`
  },
  pal: {
    group: 'Core & Runtime Packages',
    title: 'asmvel/pal — Multi-OS & All-CPU Platform Layer',
    lead: 'Run natively across 10 CPU and OS targets — x86-64, ARM64, RISC-V 64, ARMv7 32-bit, IBM POWER, IBM zSystems, macOS, Windows, and Embedded (<64 KiB SRAM).',
    html: `
      <h2 id="targets">All 10 Supported CPU &amp; OS Targets</h2>
      <p>Check all targets anytime with <code>anvil target:list</code>. Switch targets with <code>ASMVEL_TARGET=&lt;name&gt;</code>:</p>
      <div class="table-wrap"><table><thead><tr><th>Target</th><th>CPU Architecture</th><th>OS &amp; Features</th></tr></thead><tbody>
        <tr><td><code>linux-x86_64</code></td><td>Intel / AMD x86-64</td><td>Full runtime, epoll, AVX2/SSE2, NVIDIA CUDA</td></tr>
        <tr><td><code>linux-aarch64</code></td><td>ARM64 (Graviton, Pi 4/5)</td><td>Keep-alive HTTP runtime, raw <code>svc #0</code></td></tr>
        <tr><td><code>linux-riscv64</code></td><td>RISC-V 64 (RV64GC)</td><td>Keep-alive HTTP runtime, raw <code>ecall</code></td></tr>
        <tr><td><code>linux-armhf</code></td><td>ARMv7 32-bit</td><td>Keep-alive HTTP runtime, EABI <code>svc #0</code></td></tr>
        <tr><td><code>linux-ppc64le</code></td><td>IBM POWER9 / Power10</td><td>Keep-alive HTTP runtime, ELFv2 <code>sc</code></td></tr>
        <tr><td><code>linux-s390x</code></td><td>IBM zSystems Mainframe</td><td>Keep-alive HTTP runtime, big-endian <code>svc 0</code></td></tr>
        <tr><td><code>macos-arm64</code> / <code>x86_64</code></td><td>Apple Silicon &amp; Intel Mac</td><td><code>kqueue</code>, <code>SO_NOSIGPIPE</code>, Metal GPU probe</td></tr>
        <tr><td><code>windows-x86_64</code></td><td>Windows x86-64</td><td>Winsock2 <code>WSAPoll</code>, CUDA/DX12 GPU probe</td></tr>
        <tr><td><code>embedded</code></td><td>Cortex-M / Bare Metal</td><td>Freestanding HAL, 59.5 KiB static SRAM</td></tr>
      </tbody></table></div>
      <h2 id="usage">Using Portable Clock &amp; Random Helpers</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Works identically on every OS</button></div></div>
        <pre class="code-body">action_fn time_operation
    call av_pal_clock_ns             # start time in nanoseconds
    mov r12, rax
    # ... your code ...
    call av_pal_clock_ns
    sub rax, r12                     # elapsed nanoseconds
end_fn</pre>
      </div>`
  },
  core: {
    group: 'Core & Runtime Packages',
    title: 'asmvel/core — Macros, Arena Memory & .env',
    lead: 'Readable DSL macros (asmvel.inc), automatic per-request memory cleanup, .env loading, and fast string & JSON helpers.',
    html: `
      <h2 id="quick-start">Quick Start: Everyday Building Blocks</h2>
      <p>Include <code>asmvel.inc</code> at the top of any file. Memory allocated during a request with <code>av_alloc</code> or <code>av_sb_*</code> is freed automatically when the request finishes.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Reading .env &amp; Building Strings</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

action_fn welcome_banner
    cstr rdi, "APP_NAME"
    cstr rsi, "Asmvel"
    call av_env_or                   # rax = value from .env or "Asmvel"
    mov r12, rax

    call av_sb_reset
    cstr rdi, "Hello from "
    call av_sb_cstr
    mov rdi, r12
    call av_sb_cstr
    call av_sb_finish                # rax = ptr, rdx = len
end_fn</pre>
      </div>`
  },
  tls: {
    group: 'HTTP & Web Packages',
    title: 'asmvel/tls — HTTPS, TLS 1.3 & HTTP/3 QUIC',
    lead: 'Serve HTTPS with TLS 1.3, Post-Quantum encryption, HTTP/2, and HTTP/3 over QUIC directly from your binary — no Nginx needed.',
    html: `
      <h2 id="quick-start">Quick Start: Enable HTTPS + HTTP/2 + HTTP/3</h2>
      <p>Point <code>.env</code> at your certificate and run <code>anvil serve:tls</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env &amp; Terminal</button></div></div>
        <pre class="code-body">TLS_PORT=8443
TLS_CERT=storage/tls/cert.pem
TLS_KEY=storage/tls/key.pem

$ anvil serve:tls                    # serves HTTPS HTTP/1.1 + HTTP/2 + HTTP/3 QUIC
$ curl -k --http2 https://127.0.0.1:8443/api/health
$ curl -k --http3-only https://127.0.0.1:8443/api/health</pre>
      </div>`
  },
  rpc: {
    group: 'HTTP & Web Packages',
    title: 'asmvel/rpc — JSON-RPC 2.0 & gRPC',
    lead: 'Add JSON-RPC 2.0 endpoints and HTTP/2 gRPC services with built-in Protobuf v3 encoding and zero external code generators.',
    html: `
      <h2 id="quick-start">Quick Start: JSON-RPC 2.0 &amp; gRPC</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/rpc.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route "POST", "/rpc", av_rpc_dispatch, "rpc"
rpc_method  "app.ping",             Rpc_ping
grpc_method "/catalog.Catalog/Ping", Grpc_ping

action_fn Rpc_ping
    json_obj
        json_field_lit "pong", "ok"
    json_end
end_fn</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Test JSON-RPC or Run gRPC Server</button></div></div>
        <pre class="code-body">$ curl -X POST http://127.0.0.1:8000/rpc \
    -H "Content-Type: application/json" \
    -d '{"jsonrpc":"2.0","method":"app.ping","id":1}'

$ anvil serve:grpc</pre>
      </div>`
  },
  cache: {
    group: 'Data & Storage Packages',
    title: 'asmvel/cache — Caching & Rate Limiting',
    lead: 'Cache expensive responses with a TTL and rate-limit API routes using your database or Redis.',
    html: `
      <h2 id="quick-start">Quick Start: Cache a Value for 60 Seconds</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Cache Read / Write</button></div></div>
        <pre class="code-body">controller_fn StatsController_index
    strlit rdi, rsi, "home:stats"
    call av_cache_get                # rax = cached ptr (0 on miss), rdx = len
    test rax, rax
    jnz .Lhit

    # Store for 60 seconds
    strlit rdi, rsi, "home:stats"
    strlit rdx, rcx, "{\"users\":1024}"
    mov r8d, 60
    call av_cache_put
    strlit rax, rdx, "{\"users\":1024}"
.Lhit:
    mov rdi, rax
    mov rsi, rdx
    respond_json
    call av_out
end_fn</pre>
      </div>
      <p>Clear cached entries anytime with <code>anvil cache:clear</code>, or switch to Redis by setting <code>CACHE_STORE=redis</code> in <code>.env</code>.</p>`
  },
  redis: {
    group: 'Data & Storage Packages',
    title: 'asmvel/redis — Native Redis Client',
    lead: 'Talk directly to Redis over TCP — use it directly for keys/counters or as the backend for cache, sessions, and queues.',
    html: `
      <h2 id="quick-start">Quick Start: Get &amp; Set Keys</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Redis GET / SETEX</button></div></div>
        <pre class="code-body">action_fn save_banner
    strlit rdi, rsi, "site:banner"
    strlit rdx, rcx, "Maintenance at 2 AM"
    mov r8d, 300                     # expire in 300s
    call av_redis_setex

    strlit rdi, rsi, "site:banner"
    call av_redis_get                # rax = ptr, rdx = len
end_fn</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env</button></div></div>
        <pre class="code-body">REDIS_HOST=127.0.0.1
REDIS_PORT=6379
CACHE_STORE=redis
SESSION_DRIVER=redis
QUEUE_CONNECTION=redis</pre>
      </div>`
  },
  crypto: {
    group: 'Security & Accounts Packages',
    title: 'asmvel/crypto — Passwords, Encryption & Signed URLs',
    lead: 'Hash passwords with Argon2id or bcrypt, encrypt sensitive payloads with AES-256 + HMAC, and create expiring signed URLs.',
    html: `
      <h2 id="quick-start">Quick Start: Generate a Key &amp; Encrypt Data</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil key:generate
$ anvil hash:make "my-password"
$ anvil encrypt "sensitive value"
$ anvil decrypt "&lt;token&gt;"</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Create an Expiring Signed Link</button></div></div>
        <pre class="code-body">action_fn make_verify_link
    cstr rdi, "/verify/42"
    mov rsi, 3600                    # valid for 1 hour
    call av_signed_url               # rax = signed URL ptr, rdx = len
end_fn</pre>
      </div>`
  },
  events: {
    group: 'Background & Messaging Packages',
    title: 'asmvel/events — Events & Listeners',
    lead: 'Fire named events when something happens in your app and let listeners react cleanly without coupling controllers together.',
    html: `
      <h2 id="quick-start">Quick Start: Listen &amp; Dispatch</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Listeners/SendWelcome.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

listen "user.registered", on_user_registered

action_fn on_user_registered
    log_info "Welcome email queued!"
    xor eax, eax
end_fn

# Fire from any controller:
cstr rdi, "user.registered"
strlit rsi, rdx, "alice@example.com"
call av_event_dispatch</pre>
      </div>
      <p>Inspect all registered listeners with <code>anvil event:list</code>.</p>`
  },
  queue: {
    group: 'Background & Messaging Packages',
    title: 'asmvel/queue — Background Jobs & Scheduler',
    lead: 'Run slow tasks like emails, exports, and webhooks in background workers with automatic retries and cron scheduling.',
    html: `
      <h2 id="quick-start">Quick Start: Define &amp; Dispatch a Job</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Jobs/SendInvoice.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

job "send-invoice", Job_send_invoice

action_fn Job_send_invoice
    log_info "Sending invoice in background..."
    xor eax, eax                     # 0 = done, non-zero = retry later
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
      </div>`
  },
  mail: {
    group: 'Background & Messaging Packages',
    title: 'asmvel/mail — Transactional Email & SMTP',
    lead: 'Render HTML emails from templates and send them over encrypted SMTP/STARTTLS in production or log them locally during development.',
    html: `
      <h2 id="quick-start">Quick Start: Send an Email From a Template</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Controller or Background Job</button></div></div>
        <pre class="code-body">action_fn send_welcome
    view_var "name", "Alice"
    strlit rdi, rsi, "alice@example.com"
    cstr rdx, "Welcome!"
    cstr rcx, "emails.welcome"       # resources/views/emails/welcome.av.html
    call av_mail_view
end_fn</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env</button></div></div>
        <pre class="code-body">MAIL_MAILER=log                      # or "smtp"
MAIL_HOST=smtp.mailgun.org
MAIL_PORT=587
MAIL_ENCRYPTION=starttls             # starttls | smtps
MAIL_FROM_ADDRESS=hello@example.com</pre>
      </div>`
  },
  lang: {
    group: 'HTTP & Web Packages',
    title: 'asmvel/lang — Multi-Language Translations',
    lead: 'Add translations using plain JSON files like lang/es.json and switch languages automatically per user or query string.',
    html: `
      <h2 id="quick-start">Quick Start: Translate Your Views</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">lang/es.json &amp; Template</button></div></div>
        <pre class="code-body">// lang/es.json
{
  "Welcome back": "Bienvenido de nuevo"
}

&lt;!-- resources/views/home.av.html --&gt;
&lt;h1&gt;{{ __('Welcome back') }}&lt;/h1&gt;
&lt;a href="?lang=es"&gt;Español&lt;/a&gt;</pre>
      </div>`
  },
  console: {
    group: 'Core & Runtime Packages',
    title: 'asmvel/console — Custom CLI Commands',
    lead: 'Add your own terminal commands directly into your app binary with flag parsing and automatic help listings.',
    html: `
      <h2 id="quick-start">Quick Start: Add a Custom Command</h2>
      <p>Scaffold with <code>anvil make:command CleanupLogs</code> and run with <code>anvil logs:clean</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Console/Commands/CleanupLogs.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

command "logs:clean", cmd_logs_clean, "Delete old log files [--dry-run]"

action_fn cmd_logs_clean
    cstr rdi, "--dry-run"
    call av_has_flag
    test eax, eax
    jnz .Ldry
    cstr rdi, "Cleaned logs.\n"
    call av_print_cstr
    jmp .Ldone
.Ldry:
    cstr rdi, "[dry-run] Would clean logs.\n"
    call av_print_cstr
.Ldone:
    xor eax, eax
end_fn</pre>
      </div>`
  },
  ai: {
    group: 'Tooling, GPU & AI Packages',
    title: 'asmvel/ai — AI Diagnostics & Coding Agent Skills',
    lead: 'Collect secret-scrubbed crash and runtime reports with one command, send them straight to OpenAI/Anthropic/Ollama, and install agent skills.',
    html: `
      <h2 id="quick-start">Quick Start: Diagnose &amp; Install Agent Skills</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil ai:diagnose                  # inspect safe diagnostic report
$ anvil ai:diagnose --json           # JSON output for AI coding tools
$ anvil ai:diagnose --send           # send to OpenAI / Anthropic / Ollama

# Teach your AI coding assistant all Asmvel macros &amp; patterns:
$ anvil skill:install .agents/skills</pre>
      </div>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">.env</button></div></div>
        <pre class="code-body">AI_PROVIDER=openai                   # openai | anthropic | ollama
AI_MODEL=gpt-4o-mini
AI_API_KEY=sk-...</pre>
      </div>`
  },
  surreal: {
    group: 'Database & Storage Packages',
    title: 'asmvel/surreal — Full Native SurrealDB v2 SDK',
    lead: 'Pure-assembly SurrealDB v2 client over HTTP/1.1 + OpenSSL 3.5 TLS 1.3: Document CRUD, RFC 6902 Patch, Graph RELATE, HNSW Vector KNN, BM25 FTS, Live Queries & Multi-Tenant Clusters.',
    html: `
      <h2 id="multi-conn">Connect &amp; Switch Multiple SurrealDB Clusters (No .env Needed)</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Multi-Tenant SurrealDB v2</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

surreal_register "eu_prod", "https://eu.surreal.cloud:443", "acme", "prod", "eyJ..."
surreal_register "local",   "http://127.0.0.1:8000", "app", "dev"
surreal_use_conn "eu_prod"

# Document CRUD + Patch + Graph + Vector HNSW + BM25 + Live
surreal_create        "person:alice", "{\\"name\\":\\"Alice\\"}"
surreal_patch         "person:alice", "[{\\"op\\":\\"add\\",\\"path\\":\\"/verified\\",\\"value\\":true}]"
surreal_relate        "person:alice", "likes", "post:42", "{\\"weight\\":1}"
surreal_traverse      "person:alice", "-&gt;likes-&gt;post.title"
surreal_vector_search "docs", "embedding", "[0.1,0.9,0.2]", 5, "cosine"
surreal_fts           "docs", "body", "assembly"
surreal_live          "orders"</pre>
      </div>`
  },
  telemetry: {
    group: 'Tooling, GPU & AI Packages',
    title: 'asmvel/telemetry — OpenTelemetry (OTel v1.3) & Prometheus',
    lead: 'Pure-assembly W3C Trace Context (traceparent), OTLP/HTTP JSON traces/metrics/logs over TCP & TLS 1.3, custom spans, and built-in GET /metrics Prometheus exposition.',
    html: `
      <h2 id="otel-quick">Quick Start: Spans, OTLP &amp; Prometheus</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Controller + .env</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

controller_fn BillingController_charge
    otel_span_begin "billing.stripe"
    otel_counter_inc
    otel_log "INFO", "Invoice settled"
    otel_span_end
    respond_status 200
end_fn

# .env:
# OTEL_SERVICE_NAME=billing-api
# OTEL_EXPORTER_OTLP_ENDPOINT=https://otlp.example.com</pre>
      </div>`
  }
};
