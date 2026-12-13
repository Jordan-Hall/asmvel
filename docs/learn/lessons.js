// Complete 10-Lesson Interactive Course: From Zero to Bare-Metal Web Apps in Asmvel
window.ASMVEL_COURSE = [
  {
    part: 'Part I · x86-64 Assembly Basics',
    slug: '01-registers',
    num: '01',
    duration: '6 min',
    title: 'What Your CPU Actually Does: Registers & Instructions',
    lead: 'Forget intimidating textbooks. If you know variables in JavaScript, PHP, Python, or Rust, you already understand 80% of assembly—registers are just 16 variables built directly into the CPU silicon.',
    interactive: 'regsim',
    html: `
      <h2>Why Assembly Isn't Scary</h2>
      <p>Every programming language you have ever used—JavaScript, Python, Go, Rust, PHP—eventually translates down to tiny, simple instructions executed by your CPU. In Asmvel, we use <strong>Intel syntax</strong> (GNU <code>as</code> with <code>.intel_syntax noprefix</code>), which reads naturally from left to right: <code>instruction destination, source</code>.</p>
      <p>Inside an x86-64 CPU live <strong>16 general-purpose 64-bit registers</strong>. Accessing RAM takes ~50–100 nanoseconds; accessing a register takes <strong>0.3 nanoseconds</strong> (one clock cycle).</p>

      <div class="table-wrap">
        <table>
          <thead><tr><th>Register</th><th>Role in Linux / macOS (SysV ABI)</th><th>32-bit / 8-bit view</th></tr></thead>
          <tbody>
            <tr><td><code>rax</code></td><td><strong>Return value</strong> &amp; syscall number (think: <code>return val</code>)</td><td><code>eax</code> / <code>al</code></td></tr>
            <tr><td><code>rdi, rsi, rdx, rcx, r8, r9</code></td><td><strong>Function arguments 1 through 6</strong> (left to right)</td><td><code>edi, esi, edx...</code></td></tr>
            <tr><td><code>rbx, r12, r13, r14, r15</code></td><td><strong>Safe local variables</strong> (callee-saved: functions promise not to erase them!)</td><td><code>ebx, r12d...</code></td></tr>
            <tr><td><code>rsp</code> / <code>rbp</code></td><td><strong>Stack pointer</strong> &amp; frame base pointer</td><td><code>esp</code> / <code>ebp</code></td></tr>
          </tbody>
        </table>
      </div>

      <h2>Try It Live: Interactive CPU Register Simulator</h2>
      <p>Click any instruction below to step through real x86-64 instructions and watch the CPU registers and Zero Flag (<code>ZF</code>) change in real time:</p>
      <div id="regSimMount"></div>

      <h2>Intel Syntax Cheat Sheet</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Basic Instructions (destination, source)</button></div></div>
        <pre class="code-body">mov rax, 42           # rax = 42
add rax, 8            # rax = rax + 8   (now 50)
sub rax, 10           # rax = rax - 10  (now 40)
xor edi, edi          # rdi = 0         (fastest 2-byte way to zero a register!)
inc r12               # r12 = r12 + 1
mov rbx, rax          # rbx = rax       (copy 40 into rbx)</pre>
      </div>
      <div class="callout tip">
        <div class="callout-title">Why do assembly authors write <code>xor eax, eax</code> instead of <code>mov rax, 0</code>?</div>
        Writing to a 32-bit register like <code>eax</code> automatically zeroes the upper 32 bits of <code>rax</code> on x86-64, and <code>xor eax, eax</code> encodes in just <strong>2 bytes</strong> instead of 7 bytes—making your binary smaller and faster to decode!
      </div>
    `,
    quiz: {
      q: 'In x86-64 Intel syntax, what does `mov rbx, rax` do?',
      opts: [
        'Copies the value inside `rax` into `rbx` (destination is on the left)',
        'Copies the value inside `rbx` into `rax`',
        'Swaps `rax` and `rbx`'
      ],
      ans: 0,
      explain: 'Intel syntax always puts the destination FIRST (`dest, src`), just like `rbx = rax` in high-level languages.'
    }
  },
  {
    part: 'Part I · x86-64 Assembly Basics',
    slug: '02-memory-slices',
    num: '02',
    duration: '7 min',
    title: 'Memory, Pointers & Slices ([rax] vs rax)',
    lead: 'Master the single distinction that trips up beginners: holding a memory address vs reading the bytes at that address—plus why Asmvel passes strings as (ptr, len) slices.',
    html: `
      <h2><code>lea</code> (Address) vs <code>mov</code> (Value)</h2>
      <p>Square brackets <code>[...]</code> mean <strong>"go to this memory address and read/write the bytes there"</strong>—except inside <code>lea</code> (<em>Load Effective Address</em>), which computes the pointer address itself without touching RAM.</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Sections: .rodata, .bss, .text</button></div></div>
        <pre class="code-body">.section .rodata                 # Read-only constants (strings, lookup tables)
greeting: .asciz "Hello Asmvel"  # NUL-terminated bytes in binary

.bss                             # Zero-initialized writable RAM (0 bytes on disk!)
counter:  .skip 8                # Reserve 8 bytes (one 64-bit integer)

.text                            # Executable machine instructions
    lea rax, [rip + greeting]    # rax = pointer ADDRESS of "Hello Asmvel"
    movzx ecx, byte ptr [rax]    # ecx = 'H' (0x48) — reads 1 byte at [rax]
    mov qword ptr [rip + counter], 99   # store 64-bit int 99 into RAM
    mov rdx, [rip + counter]     # load 99 back from RAM into rdx</pre>
      </div>

      <h2>Why Asmvel Uses <code>(ptr, len)</code> Slices Everywhere</h2>
      <p>Traditional C strings rely on scanning for a trailing <code>0</code> byte (<code>strlen</code>), which breaks on binary payloads and forces copies whenever you take a substring. Instead, Asmvel passes strings in <strong>two registers: pointer + byte length</strong>—just like Rust <code>&amp;str</code> or Go <code>string</code>!</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Zero-Copy Slices in Asmvel</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

    # strlit puts pointer in rdi AND exact byte length in rsi (zero runtime strlen!)
    strlit rdi, rsi, "HTTP/3 over QUIC"
    call av_out                  # writes all 16 bytes straight to output buffer

    # Need a C-style NUL-terminated string pointer? Use cstr:
    cstr rdi, "APP_ENV"
    call av_env                  # returns slice: rax = value_ptr, rdx = value_len</pre>
      </div>
      <div class="callout">
        <div class="callout-title">Memory Convention to Remember</div>
        Whenever an Asmvel helper returns a string slice (like <code>av_env</code>, <code>av_param</code>, <code>av_input</code>, or <code>av_storage_get</code>), it always returns <strong><code>rax</code> = pointer</strong> and <strong><code>rdx</code> = length</strong>.
      </div>
    `,
    quiz: {
      q: 'What is the difference between `lea rax, [rip + greeting]` and `movzx eax, byte ptr [rbx]`?',
      opts: [
        '`lea` loads the memory address (pointer) of `greeting`; `movzx ... [rbx]` reads 1 byte from memory at address `rbx`',
        'Both read bytes from RAM',
        '`lea` allocates heap memory with malloc'
      ],
      ans: 0,
      explain: '`lea` computes an address into a register without reading memory, whereas `mov` / `movzx` with `[...]` dereferences the pointer and reads from RAM.'
    }
  },
  {
    part: 'Part I · x86-64 Assembly Basics',
    slug: '03-control-flow',
    num: '03',
    duration: '6 min',
    title: 'Control Flow, Comparisons & Loops',
    lead: 'There is no magic behind if/else or for loops—just compare two values to set CPU flags, then jump to a label.',
    html: `
      <h2>How <code>if / else</code> Works in Silicon</h2>
      <p>The CPU keeps a tiny set of 1-bit flags (Zero Flag <code>ZF</code>, Sign Flag <code>SF</code>, Carry Flag <code>CF</code>). Instructions like <code>cmp a, b</code> (compute <code>a - b</code> and discard result) or <code>test a, a</code> (check if zero/negative) set those flags, and conditional jumps branch on them:</p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Jump</th><th>Meaning</th><th>When to use</th></tr></thead>
          <tbody>
            <tr><td><code>je</code> / <code>jz</code></td><td>Jump if Equal / Zero</td><td>After <code>cmp rax, 200</code> or <code>test rax, rax</code></td></tr>
            <tr><td><code>jne</code> / <code>jnz</code></td><td>Jump if Not Equal / Non-zero</td><td>Checking if a pointer is non-NULL</td></tr>
            <tr><td><code>jl</code> / <code>jge</code></td><td>Signed Less / Greater-or-Equal</td><td>Signed integers (e.g. negative error codes <code>&lt; 0</code>)</td></tr>
            <tr><td><code>jb</code> / <code>jae</code></td><td>Unsigned Below / Above-or-Equal</td><td>Loop indices &amp; buffer lengths (<code>cmp rcx, len</code>)</td></tr>
            <tr><td><code>js</code> / <code>jns</code></td><td>Jump if Sign (negative) / Non-negative</td><td>Checking if <code>av_find</code> returned <code>-1</code>!</td></tr>
          </tbody>
        </table>
      </div>

      <h2>A Complete Loop in 8 Lines</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Sum 0..9 + Local Numeric Labels</button></div></div>
        <pre class="code-body">    xor eax, eax        # sum = 0
    xor ecx, ecx        # i = 0
10: cmp rcx, 10         # is i >= 10?
    jae 20f             # yes -> jump FORWARD to label 20:
    add rax, rcx        # sum += i
    inc rcx             # i++
    jmp 10b             # jump BACKWARD to label 10:
20: # rax now equals 45!</pre>
      </div>
      <div class="callout warn">
        <div class="callout-title">GAS Tip: Never Use Leading Zeros on Numeric Labels!</div>
        GNU Assembler allows reusable numeric labels like <code>1:</code>, <code>10:</code>, <code>20:</code> referenced with <code>b</code> (backward) or <code>f</code> (forward). Never write <code>01:</code>—GAS parses leading zero as octal! Always use <code>1:</code>, <code>10:</code>, or named local labels like <code>.Ldone:</code>.
      </div>
    `,
    quiz: {
      q: 'Why do we check `test rax, rax; js .Lnot_found` after calling `av_find`?',
      opts: [
        '`av_find` returns `-1` when not found; `js` jumps if the sign bit is set (negative)',
        '`js` jumps when `rax` is zero',
        '`js` means "jump string"'
      ],
      ans: 0,
      explain: 'Index `0` is a valid match at the start of a string! `av_find` returns `-1` on miss, so `js` (Jump if Sign / negative) catches misses while accepting index `0`.'
    }
  },
  {
    part: 'Part I · x86-64 Assembly Basics',
    slug: '04-functions-abi',
    num: '04',
    duration: '8 min',
    title: 'Functions, The Stack & The SysV Calling Convention',
    lead: 'Learn the exact rules that let your assembly call C libraries (OpenSSL, SQLite, zlib) and Asmvel helpers cleanly with zero crashes.',
    html: `
      <h2>The 3 Golden Rules of x86-64 Functions</h2>
      <ol>
        <li><strong>Arguments go in <code>rdi, rsi, rdx, rcx, r8, r9</code></strong> (1st through 6th integer/pointer argument). Return value comes back in <code>rax</code> (and <code>rdx</code> for a 2nd return value like slice length).</li>
        <li><strong>Callee-saved vs Caller-saved:</strong> Any function you <code>call</code> is allowed to overwrite <code>rax, rcx, rdx, rsi, rdi, r8–r11</code>! If you want a value to survive across a <code>call</code>, keep it in <strong><code>rbx, r12, r13, r14, r15</code></strong> (and restore them before <code>ret</code>).</li>
        <li><strong>The 16-Byte Stack Alignment Rule:</strong> When <code>call fn</code> executes, the CPU pushes an 8-byte return address onto the stack, leaving <code>rsp % 16 == 8</code>. Before calling ANY C library function (like <code>SSL_read</code> or <code>snprintf</code>), <code>rsp</code> MUST be a multiple of 16 (<code>rsp % 16 == 0</code>), or SSE instructions like <code>movaps</code> will immediately crash with <code>SIGSEGV</code>!</li>
      </ol>

      <h2>Visual Stack Frame Layout</h2>
      <div style="border:1px solid var(--border);border-radius:8px;padding:18px;background:var(--bg-subtle);margin:18px 0;font:12.5px/1.6 var(--mono)">
        <div style="display:grid;gap:6px;max-width:520px">
          <div style="padding:8px 12px;border:1px solid var(--border);border-radius:4px;background:var(--bg)"><b>[rbp + 8]</b> &nbsp; Return Address (pushed by <code>call</code> — 8 bytes)</div>
          <div style="padding:8px 12px;border:1px solid var(--border);border-radius:4px;background:var(--bg)"><b>[rbp + 0]</b> &nbsp; Saved <code>rbp</code> (pushed by <code>controller_fn</code> — now 16B aligned!)</div>
          <div style="padding:8px 12px;border:1px solid var(--red-border);border-radius:4px;background:var(--red-soft)"><b>[rbp - 8..-40]</b> &nbsp; Saved <code>rbx, r12, r13, r14, r15</code> (5 pushes = 40B)</div>
          <div style="padding:8px 12px;border:1px solid var(--border);border-radius:4px;background:var(--bg)"><b>[rsp + 0..]</b> &nbsp; Padding (+8B) + local stack buffer &rarr; <b><code>rsp % 16 == 0</code> guaranteed!</b></div>
        </div>
      </div>

      <h2>How Asmvel Makes This Effortless</h2>
      <p>Instead of counting pushes by hand, wrap your functions in Asmvel's <code>action_fn</code> / <code>controller_fn</code> and <code>end_fn</code> macros—they save <code>rbx, r12–r15</code> and enforce 16-byte stack alignment automatically:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Safe Function with action_fn / end_fn</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

### Greet a name slice (rdi=name_p, rsi=name_l) into response buffer.
action_fn write_greeting
    mov r12, rdi               # safe! r12 survives calls
    mov r13, rsi               # safe! r13 survives calls
    strlit rdi, rsi, "Hello, "
    call av_out                # r12 and r13 are untouched!
    mov rdi, r12
    mov rsi, r13
    call av_out
end_fn                         # restores r12, r13, alignment, and returns!</pre>
      </div>
    `,
    quiz: {
      q: 'You put a value in `rcx`, call `av_out`, and then use `rcx` afterward. What happens?',
      opts: [
        'Bug! `rcx` is caller-saved, so `av_out` is allowed to overwrite it. Use `rbx` or `r12–r15` instead.',
        'Nothing—`rcx` is guaranteed preserved across all function calls',
        'The assembler rejects using `rcx`'
      ],
      ans: 0,
      explain: 'Under the SysV ABI, `rbx, rbp, r12–r15` are callee-saved (preserved across calls), while `rax, rcx, rdx, rsi, rdi, r8–r11` can be clobbered by any `call`.'
    }
  },
  {
    part: 'Part I · x86-64 Assembly Basics',
    slug: '05-syscalls-pal',
    num: '05',
    duration: '6 min',
    title: 'Talking to the Kernel: Syscalls & Cross-Platform PAL',
    lead: 'See how assembly talks directly to Linux, macOS, Windows, and bare-metal microcontrollers—with zero C runtime needed.',
    html: `
      <h2>A Complete Linux Program in 12 Lines (Zero libc!)</h2>
      <p>On Linux x86-64, you ask the kernel to write to stdout or open a TCP socket directly via the <code>syscall</code> instruction (syscall number in <code>rax</code>, args in <code>rdi, rsi, rdx, r10, r8, r9</code>):</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">hello.s — Pure Kernel Syscalls</button></div></div>
        <pre class="code-body">.intel_syntax noprefix
.section .rodata
msg: .ascii "Hello from bare metal!\n"

.text
.globl _start
_start:
    mov eax, 1                 # SYS_write (1)
    mov edi, 1                 # fd = stdout (1)
    lea rsi, [rip + msg]       # buf
    mov edx, 23                # len
    syscall                    # kernel executes write(1, msg, 23)!

    mov eax, 60                # SYS_exit (60)
    xor edi, edi               # exit code 0
    syscall</pre>
      </div>

      <h2>How Asmvel Runs Across All 7 OS &amp; CPU Targets</h2>
      <p>Different CPUs and OSes use different instructions to talk to the OS—Linux ARM64 uses <code>svc #0</code>, RISC-V uses <code>ecall</code>, macOS calls <code>libSystem</code>, Windows uses Win64 <code>Winsock2</code>/<code>Win32</code>, and microcontrollers have no OS at all. Asmvel isolates all OS/ISA calls in <strong><code>packages/pal/targets/&lt;triple&gt;/</code></strong>:</p>
      <ul>
        <li><code>av_pal_read</code> / <code>av_pal_write</code> / <code>av_pal_open</code> / <code>av_pal_mkdir</code> / <code>av_pal_rename</code> / <code>av_pal_sendfile</code></li>
        <li><code>av_pal_socket_tcp</code> / <code>av_pal_poll_create</code> / <code>av_pal_poll_wait</code> (<code>epoll</code>, <code>kqueue</code>, <code>WSAPoll</code>)</li>
        <li><code>av_pal_clock_ns</code> / <code>av_pal_random</code> (<code>getrandom</code>, <code>arc4random_buf</code>, <code>BCryptGenRandom</code>, hardware RNG)</li>
      </ul>
    `,
    quiz: {
      q: 'What instruction invokes a Linux kernel system call on x86-64 vs ARM64 vs RISC-V?',
      opts: [
        'x86-64: `syscall`, ARM64: `svc #0`, RISC-V: `ecall`',
        'All three architectures use `int 0x80`',
        'Assembly cannot call the OS kernel directly without C'
      ],
      ans: 0,
      explain: 'Each architecture has its own trap-to-kernel instruction—Asmvel abstracts all of them behind `packages/pal/targets/<target>/`.'
    }
  },
  {
    part: 'Part II · Coding Real Apps in Asmvel',
    slug: '06-first-asmvel-app',
    num: '06',
    duration: '7 min',
    title: 'Your First Asmvel Web API & The DSL',
    lead: 'Now that you understand registers, slices, and functions, watch how fast it is to build a real 95 KiB web API with Asmvel’s ergonomic macros.',
    html: `
      <h2>Step 1: Declare Only the Packages You Need</h2>
      <p>Create a project folder with an <code>asmvel.packages</code> manifest. Asmvel only assembles and links the packages you list—zero dead weight:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">asmvel.packages</button></div></div>
        <pre class="code-body">framework_git = https://github.com/Jordan-Hall/asmvel.git
packages = pal core http console</pre>
      </div>

      <h2>Step 2: Write Routes &amp; Controllers in <code>routes/api.s</code></h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">routes/api.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

route_group "/api"
    route "GET", "/hello/{name}", HelloController_show, "api.hello"
end_group

controller_fn HelloController_show
    param "name"                       # extracts {name} -> rax=ptr, rdx=len
    mov   r12, rax
    mov   r13, rdx

    respond_json                       # sets Content-Type: application/json
    json_obj
        json_field_lit  "message", "Welcome to bare metal"
        json_field_str  "name", r12, r13
        json_field_int  "binary_kib", 95
    json_end
end_fn</pre>
      </div>

      <h2>Step 3: Build &amp; Serve in 0.10 Seconds</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Terminal</button></div></div>
        <pre class="code-body">$ anvil package:sync     # fetches framework packages into .asmvel/framework
$ anvil serve            # builds build/app in ~0.10s and starts epoll server on :8000
$ curl http://127.0.0.1:8000/api/hello/Jordan
{"message":"Welcome to bare metal","name":"Jordan","binary_kib":95}</pre>
      </div>
    `,
    quiz: {
      q: 'Why does Asmvel need zero startup code to register routes declared with `route "GET", ...`?',
      opts: [
        'The `route` macro emits each route into a custom retained ELF linker section (`asmvel_routes`) that the linker collects automatically',
        'Anvil runs a Python script at startup to scan your files',
        'Routes are parsed from comments at runtime'
      ],
      ans: 0,
      explain: 'Custom linker sections with `SHF_GNU_RETAIN` let the linker gather all routes, commands, models, and tests at build time with zero runtime overhead.'
    }
  },
  {
    part: 'Part II · Coding Real Apps in Asmvel',
    slug: '07-requests-validation',
    num: '07',
    duration: '7 min',
    title: 'Requests, Validation & RFC 9457 Errors',
    lead: 'Parse JSON, form data, and file uploads transparently, enforce any of 37 built-in validation rules, and emit standards-compliant errors.',
    html: `
      <h2>Reading &amp; Validating JSON / Form Bodies</h2>
      <p>The <code>validate</code> macro inspects the incoming request (JSON, form-urlencoded, or multipart) against pipe-separated rules. If validation fails, it automatically emits a <code>422 Unprocessable Content</code> JSON error map (for JSON clients) or flashes errors + old input and redirects back (for web forms) and jumps to your failure label:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Controllers/ArticleController.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

controller_fn ArticleController_store
    validate "title:required|string|min:3|max:140;body:required|string", .Linvalid

    json_input "title"                 # reads from JSON OR form body transparently!
    mov   r12, rax
    mov   r13, rdx

    respond_status 201
    respond_json
    json_obj
        json_field_lit "status", "published"
        json_field_str "title", r12, r13
    json_end
.Linvalid:
end_fn</pre>
      </div>

      <h2>RFC 9457 Problem Details &amp; Guard Macros</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Clean Error Aborts</button></div></div>
        <pre class="code-body">controller_fn ArticleController_show
    param "id"
    abort_if_zero rdx, 404
    # Clients sending Accept: application/problem+json automatically get RFC 9457 JSON:
    problem_abort 404, "Article was not found"
end_fn</pre>
      </div>
    `,
    quiz: {
      q: 'What does `validate "email:required|email", .Lfail` do when an API client sends an invalid email?',
      opts: [
        'Writes a 422 JSON validation error payload automatically and jumps to `.Lfail` so your controller exits cleanly',
        'Crashes the worker process',
        'Silently ignores the invalid email'
      ],
      ans: 0,
      explain: '`validate` handles the entire 422 JSON / web flash-redirect response for you and jumps to your `.Lfail` label to skip the rest of the controller.'
    }
  },
  {
    part: 'Part II · Coding Real Apps in Asmvel',
    slug: '08-orm-databases',
    num: '08',
    duration: '8 min',
    title: 'Databases & Asmvel ORM (Zero N+1)',
    lead: 'Declare models, relationships, and soft deletes in 3 lines—and run identically against SQLite, pure-assembly MySQL 8.4, or PostgreSQL.',
    html: `
      <h2>Declaring Models &amp; Relationships</h2>
      <p>The <code>model</code> and <code>belongs_to</code> macros register schema metadata (table name, mass-assignable <code>fillable</code> columns, soft deletes, ownership column, and pagination defaults) at compile time:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Models/Post.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

model User, "users", fillable="name,email"
model Post, "posts", fillable="title,body,user_id", soft_deletes=1, owner="user_id", per_page=25
belongs_to Post, "author", User, "user_id"</pre>
      </div>

      <h2>Batched Eager Loading &amp; Pagination (Zero N+1!)</h2>
      <p><code>q_with rbx, "author"</code> collects all distinct <code>user_id</code> values from the page and fetches all authors in <strong>one single batched <code>WHERE id IN (...)</code> query</strong>—the exact query pattern powering our 8,329 RPS MySQL 8.4 benchmark:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">app/Controllers/PostController.s</button></div></div>
        <pre class="code-body">controller_fn PostController_index
    respond_json
    query           Post               # rax = new query builder handle
    mov             rbx, rax
    q_with          rbx, "author"      # 1 batched IN (...) query!
    q_order_by      rbx, "id", 1       # ORDER BY id DESC
    q_paginate_json rbx, 25            # reads ?page= &amp; streams JSON paginator
end_fn</pre>
      </div>
      <p>Switch databases purely through <code>.env</code> (<code>DB_CONNECTION=sqlite|mysql|pgsql</code>) and run <code>anvil migrate --seed</code>.</p>
    `,
    quiz: {
      q: 'How many SQL queries does `q_with rbx, "author"` run to load authors for 50 posts?',
      opts: [
        '1 batched `WHERE id IN (...)` query (avoiding the 50-query N+1 problem)',
        '50 separate queries—one per post',
        'Zero—it reads from a static JSON file'
      ],
      ans: 0,
      explain: 'Batched eager loading runs a single `IN (...)` query for all unique foreign keys on the page and attaches each author object while streaming JSON.'
    }
  },
  {
    part: 'Part II · Coding Real Apps in Asmvel',
    slug: '09-views-auth-s3',
    num: '09',
    duration: '8 min',
    title: 'AOT Templates, Inertia.js, Auth & S3/R2 Storage',
    lead: 'Render templates compiled to machine code, power React/Vue SPAs with Inertia.js, hash passwords with RFC 9106 Argon2id, and upload straight to Cloudflare R2 / AWS S3.',
    html: `
      <h2>Server-Rendered AOT Templates vs Inertia.js SPAs</h2>
      <p>Choose either classic server-rendered HTML templates (compiled directly to x86-64 machine code by <code>anvil view:cache</code>) or drive React/Vue/Svelte SPAs natively with <code>packages/inertia</code>:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">AOT Template + Inertia Controller</button></div></div>
        <pre class="code-body"># resources/views/dashboard.html (compiled AOT via `anvil view:cache`):
@extends('layouts.app')
@section('content')
  &lt;h1&gt;Welcome, {{ $user }}&lt;/h1&gt;
  @forelse($notes as $note)
    &lt;p&gt;{{ $note-&gt;body }}&lt;/p&gt;
  @empty
    &lt;p&gt;No notes yet.&lt;/p&gt;
  @endforelse
@endsection

# Or render an Inertia.js v1/v2 SPA page in 3 lines:
controller_fn DashboardController_spa
    inertia_lit "Dashboard", "{\"user\":\"Alice\",\"tier\":\"bare-metal\"}"
end_fn</pre>
      </div>

      <h2>Built-In AWS SigV4 S3 / Cloudflare R2 Storage</h2>
      <p>Switch <code>FILESYSTEM_DISK=s3</code> in <code>.env</code> and your <code>storage_write</code> / <code>storage_get</code> calls sign requests with hardware SHA-NI <code>AWS4-HMAC-SHA256</code> and talk directly to AWS S3, Cloudflare R2, or MinIO over TLS 1.3:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Safe Avatar Upload -> S3 / R2</button></div></div>
        <pre class="code-body">controller_fn AvatarController_store
    validate "avatar:required|image|max:1024", .Lfail
    file_upload "avatar"               # rax=data_p, rdx=data_l
    mov   r14, rax
    mov   r15, rdx
    strlit r12, r13, "avatars/user.png"
    storage_write r12, r13, r14, r15   # writes to active disk (public/local/s3/memory)
.Lfail:
end_fn</pre>
      </div>
    `,
    quiz: {
      q: 'What does `anvil view:cache` do to your HTML templates?',
      opts: [
        'Compiles every template ahead-of-time into native x86-64 machine code using Asmvel’s pure-assembly AOT compiler',
        'Minifies whitespace with a JavaScript bundler',
        'Uploads them to a CDN'
      ],
      ans: 0,
      explain: '`tools/anvil/viewc.s` compiles templates directly into `.s` assembly linked into `build/app`, eliminating template parsing overhead at request time.'
    }
  },
  {
    part: 'Part II · Coding Real Apps in Asmvel',
    slug: '10-testing-ship',
    num: '10',
    duration: '7 min',
    title: 'Testing in Pure Assembly, HTTP/3 & Publishing Packages',
    lead: 'Write microsecond pure-assembly unit & E2E HTTP tests, diagnose bugs with AI, serve HTTP/3 QUIC in production, and publish self-documented packages.',
    html: `
      <h2>Step 1: Write Pure-Assembly Unit &amp; E2E Tests</h2>
      <p>With <code>packages/testing</code>, you can test both low-level functions AND full HTTP routes in-process in microseconds:</p>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">tests/Feature/HelloTest.s</button></div></div>
        <pre class="code-body">.include "asmvel.inc"

test_case "Feature/API", "GET /api/hello/Jordan returns greeting JSON", test_hello
test_fn test_hello
    test_get_json "/api/hello/Jordan"
    assert_status 200
    assert_ctype  "application/json"
    assert_body_contains "\"name\":\"Jordan\""
end_fn</pre>
      </div>
      <p>Run <code>anvil test:unit</code> (0 ms!) or <code>anvil test</code> to run both your pure-assembly tests and full external protocol checks.</p>

      <h2>Step 2: Ship HTTP/3 QUIC + TLS 1.3 Post-Quantum</h2>
      <div class="code-window">
        <div class="code-tabs"><div class="code-tab-list"><button class="code-tab active" type="button">Production Launch, AI Triage &amp; Package Publishing</button></div></div>
        <pre class="code-body"># Serve TLS 1.3 PQ (X25519MLKEM768) + HTTP/2 (h2) + HTTP/3 QUIC:
$ anvil serve:tls

# Hit an issue? Send a secret-scrubbed diagnostic bundle straight to your AI over TLS 1.3:
$ AI_API_URL=http://127.0.0.1:11434/v1/chat/completions anvil ai:diagnose --send

# Create, self-document, and publish your own reusable assembly package:
$ anvil package:new asmvel-jwt
$ cd packages/asmvel-jwt
$ anvil package:publish          # validates package.conf + README.md for GitHub &amp; registry!</pre>
      </div>
      <div class="callout tip">
        <div class="callout-title">Congratulations!</div>
        You now understand x86-64 registers, slices, control flow, the SysV ABI, syscalls, Asmvel’s DSL, ORM, AOT views, S3/R2, pure-assembly testing, and HTTP/3 deployment. Explore the <a href="../docs/" style="color:var(--red);font-weight:600">15-Chapter Reference Docs</a> or browse all <a href="../packages/" style="color:var(--red);font-weight:600">21 Official Packages</a>!
      </div>
    `,
    quiz: {
      q: 'How do you self-document an exported assembly symbol so `anvil doc` indexes it for the hosted docs.rs explorer?',
      opts: [
        'Place `###` (or `#`) doc-comments directly above `.globl` / `.macro` and add a package `README.md`, then run `anvil doc`',
        'Write a separate XML manifest file by hand',
        'Upload a PDF to GitHub Releases'
      ],
      ans: 0,
      explain: '`anvil doc` (implemented in pure x86-64 assembly) scans `README.md` and `###` / `#` doc-comments across `.s` and `.inc` files to generate `docs/registry/docs/<pkg>.json`.'
    }
  }
];
