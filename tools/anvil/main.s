.include "common.inc"

.text
# ============================================================== usage / main
afn print_usage
    lit rdi, "\nAsmvel anvil v1.0.0 (pure assembly native CLI & package manager)\n\n  new <name> [--starter=S]      Scaffold a new Asmvel project (starters: api, fullstack, inertia, grpc, surreal)\n  dev                           Hot-reload dev server (auto-rebuilds app/ & routes/)\n  check [path] [--strict]       Static memory, stack, leak & ABI checker for .s files\n  doctor                        Check native assemblers, cross-toolchains & environment\n  build [--target=T] [--profile=P] [--debug]\n                                Assemble target package (pal-T) & app into build/\n                                Profiles: release (default), embedded (<64K), tiny (<8K)\n                                --debug emits DWARF line info (-g) & keeps symbols for gdb/lldb\n  serve                         Build, then serve HTTP/1.1 & HTTP/2 h2c (prefork + epoll)\n  serve:tls                     Build, then serve TLS 1.3 PQ + HTTP/2 (h2) + HTTP/3 (QUIC)\n  serve:h3                      Build, then serve standalone HTTP/3 over QUIC (RFC 9114)\n  serve:grpc                    Build, then serve HTTP/2 (h2c) gRPC + Protobuf\n  view:cache                    Compile templates AOT to x86-64 machine code (native)\n  view:clear                    Remove AOT compiled views\n  doc [package]                 Build or view Rustdoc-style code & README docs (native)\n  registry:build                Generate package registry & docs.rs symbol index (native)\n  test                          Run native pure-assembly tests + official spec & e2e suites\n  test:unit [--filter=TEXT]     Run native pure-assembly unit & in-process E2E tests only\n\n  AI-First Diagnostics & Agent Skills:\n  ai:diagnose [--json|--send]   Collect/send secret-scrubbed AI diagnostic bundle\n  skill:list                    List built-in AI coding agent skills\n  skill:install [dir]           Install Asmvel skills (default: .agents/skills)\n\n  Targets (installable pal-<target> packages — pass --target=<T> or target = <T>):\n  target:list                   List all 14 targets (8-bit AVR Arduino to Mainframes & Wasm32)\n\n  Packages (git, anvil.lock & direct github.com/owner/repo[@ref]):\n  package:list                  List active packages, deps, and libraries\n  package:lock                  Generate deterministic anvil.lock pinning versions & git SHAs\n  package:search [query]        Search packages & display hosted docs.rs URLs\n  package:sync                  Fetch/update framework packages via git (asmvel.packages)\n  package:install <spec> [name] Install from github.com/owner/repo[@ref] or git URL\n  package:add <name>            Enable a package in asmvel.packages\n  package:remove <name>         Disable a package in asmvel.packages\n  package:new <name>            Scaffold a new package with README.md under packages/<name>\n  package:publish               Validate package.conf/README.md & publish checklist\n\n  Generators (support nested paths like Admin/UserController):\n  make:controller Name          make:middleware Name      make:model Name\n  make:migration name           make:view dotted.name     make:job Name\n  make:event Name               make:listener Name        make:mail Name\n  make:command Name             make:seeder Name          make:test Name\n\n  Any other command builds and runs build/app <command>:\n"
    xor eax, eax
    call printf@PLT
    lit rdi, "build/app"
    call file_exists
    test eax, eax
    jz 9f
    sub rsp, 32
    lit rax, "build/app"
    mov [rsp], rax
    lit rax, "list"
    mov [rsp + 8], rax
    mov qword ptr [rsp + 16], 0
    mov rdi, rsp
    call run_proc
    add rsp, 32
9:  aret

afn main, 64
    mov [rip + g_argc], rdi
    mov [rip + g_argv], rsi
    call init_self_dir
    cmp qword ptr [rip + g_argc], 2
    jge 1f
    call print_usage
    xor eax, eax
    aret
1:  mov rax, [rip + g_argv]
    mov rbx, [rax + 8]                # cmd
    # list / -h / --help
    mov rdi, rbx
    lit rsi, "list"
    call strcmp@PLT
    test eax, eax
    jz .Lm_help
    mov rdi, rbx
    lit rsi, "-h"
    call strcmp@PLT
    test eax, eax
    jz .Lm_help
    mov rdi, rbx
    lit rsi, "--help"
    call strcmp@PLT
    test eax, eax
    jnz 2f
.Lm_help:
    call print_usage
    xor eax, eax
    aret
2:  # new / doctor / dev
    mov rdi, rbx
    lit rsi, "new"
    call strcmp@PLT
    test eax, eax
    jnz 2001f
    call cmd_new
    aret
2001: mov rdi, rbx
    lit rsi, "doctor"
    call strcmp@PLT
    test eax, eax
    jnz 2002f
    call cmd_doctor
    aret
2002: mov rdi, rbx
    lit rsi, "dev"
    call strcmp@PLT
    test eax, eax
    jnz 20021f
    call cmd_dev
    aret
20021: mov rdi, rbx
    lit rsi, "check"
    call strcmp@PLT
    test eax, eax
    jz 20022f
    mov rdi, rbx
    lit rsi, "audit"
    call strcmp@PLT
    test eax, eax
    jnz 2003f
20022: call cmd_check
    aret
2003: # build [--target=<triple>] [--profile=<release|embedded|tiny>]
    mov rdi, rbx
    lit rsi, "build"
    call strcmp@PLT
    test eax, eax
    jnz 3f
    mov byte ptr [rip + g_cli_target], 0
    mov byte ptr [rip + g_cli_profile], 0
    mov qword ptr [rip + g_cli_debug], 0
    mov r12, 2
    mov r13, [rip + g_argv]
201: cmp r12, [rip + g_argc]
    jae 209f
    mov r14, [r13 + r12*8]
    # --target=<val>
    mov rdi, r14
    lit rsi, "--target="
    mov edx, 9
    call strncmp@PLT
    test eax, eax
    jnz 202f
    lea rdi, [rip + g_cli_target]
    lea rsi, [r14 + 9]
    mov edx, 62
    call strncpy@PLT
    jmp 208f
202: # --target <val>
    mov rdi, r14
    lit rsi, "--target"
    call strcmp@PLT
    test eax, eax
    jnz 203f
    inc r12
    cmp r12, [rip + g_argc]
    jae 209f
    lea rdi, [rip + g_cli_target]
    mov rsi, [r13 + r12*8]
    mov edx, 62
    call strncpy@PLT
    jmp 208f
203: # --profile=<val>
    mov rdi, r14
    lit rsi, "--profile="
    mov edx, 10
    call strncmp@PLT
    test eax, eax
    jnz 204f
    lea rdi, [rip + g_cli_profile]
    lea rsi, [r14 + 10]
    mov edx, 30
    call strncpy@PLT
    jmp 208f
204: # --profile <val>
    mov rdi, r14
    lit rsi, "--profile"
    call strcmp@PLT
    test eax, eax
    jnz 205f
    inc r12
    cmp r12, [rip + g_argc]
    jae 209f
    lea rdi, [rip + g_cli_profile]
    mov rsi, [r13 + r12*8]
    mov edx, 30
    call strncpy@PLT
    jmp 208f
205: # --debug / -g
    mov rdi, r14
    lit rsi, "--debug"
    call strcmp@PLT
    test eax, eax
    jz 2051f
    mov rdi, r14
    lit rsi, "-g"
    call strcmp@PLT
    test eax, eax
    jnz 208f
2051: mov qword ptr [rip + g_cli_debug], 1
208: inc r12
    jmp 201b
209: call cmd_build
    test eax, eax
    jnz 21f
    lea rdi, [rip + g_target]
    lit rsi, "linux-x86_64"
    call strcmp@PLT
    test eax, eax
    jnz 210f
    lit rdi, "Built build/app (target: linux-x86_64)."
    call info_msg
    xor eax, eax
    aret
210: sub rsp, 128
    mov rdi, rsp
    mov esi, 128
    lit rdx, "Built target %s (package: pal-%s) into build/%s/."
    lea rcx, [rip + g_target]
    lea r8, [rip + g_target]
    lea r9, [rip + g_target]
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call info_msg
    add rsp, 128
    xor eax, eax
21: aret
3:  # skill:list / skill:install
    mov rdi, rbx
    lit rsi, "skill:list"
    call strcmp@PLT
    test eax, eax
    jnz 301f
    lit rdi, "\n  SKILL             DESCRIPTION\n  -----------------------------------------------------------------------------\n  asmvel            Core framework, macros, routing, Asmvel ORM, AOT views, anvil\n  asmvel-debug      AI-first diagnostics (ai:diagnose), crash & RIP triage\n  asmvel-packages   Modular assembly packages & direct github.com/owner/repo imports\n  asmvel-rpc        JSON-RPC 2.0, Protobuf v3, HTTP/2 gRPC, HTTP/3 QUIC\n\n  Install into your project or agent: anvil skill:install [.agents/skills]\n\n"
    xor eax, eax
    call printf@PLT
    xor eax, eax
    aret
301: mov rdi, rbx
    lit rsi, "skill:install"
    call strcmp@PLT
    test eax, eax
    jnz 302f
    # Copy <self_dir>/skills/* (or .asmvel/framework/skills/*) to dest (default .agents/skills)
    lit r12, ".agents/skills"
    cmp qword ptr [rip + g_argc], 3
    jl 3011f
    mov rax, [rip + g_argv]
    mov r12, [rax + 16]
3011: sub rsp, 1024
    mov rdi, rsp
    mov esi, 512
    lit rdx, "%s/skills"
    lea rcx, [rip + self_dir]
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call is_dir
    test eax, eax
    jnz 3012f
    mov rdi, rsp
    lit rsi, ".asmvel/framework/skills"
    call safe_strcpy
3012: lea rdi, [rsp + 512]
    mov esi, 512
    lit rdx, "mkdir -p '%s' && cp -r '%s'/* '%s'/"
    mov rcx, r12
    mov r8, rsp
    mov r9, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    call system@PLT
    add rsp, 1024
    lit rdi, "Installed Asmvel agent skills."
    call info_msg
    xor eax, eax
    aret
302: # target:list
    mov rdi, rbx
    lit rsi, "target:list"
    call strcmp@PLT
    test eax, eax
    jnz 30f
    lit rdi, "\n  TARGET           TIER    CPU ISA          ABI / FORMAT      I/O ENGINE            STATUS\n  -------------------------------------------------------------------------------------------------------------\n  linux-x86_64     Tier 1  x86-64 / AVX2    ELF64 / SysV      epoll + io_uring      [full runtime + CUDA/SIMD]\n  linux-aarch64    Tier 1  ARM64 (AArch64)  ELF64 / AAPCS64   prefork + svc #0      [production runtime + drain]\n  macos-arm64      Tier 2  Apple Silicon    Mach-O / AAPCS64  kqueue + Metal probe  [keep-alive runtime + PAL]\n  macos-x86_64     Tier 2  Intel Mac        Mach-O / SysV     kqueue + libSystem    [keep-alive runtime + PAL]\n  windows-x86_64   Tier 2  x86-64 Windows   PE-COFF / Win64   WSAPoll + CUDA/DX12   [keep-alive runtime + PAL]\n  linux-riscv64    Tier 2  RISC-V 64        ELF64 / LP64D     epoll + ecall         [keep-alive runtime + PAL]\n  wasm32           Tier 2  WebAssembly 1.0  Wasm / WASI P1    Linear RAM + Edge/Web [pure .wat HTTP runtime]\n  linux-armhf      Tier 3  ARMv7 32-bit     ELF32 / EABI      svc #0 syscalls       [keep-alive runtime + PAL]\n  linux-ppc64le    Tier 3  IBM POWER9/10    ELF64 / ELFv2     sc syscalls           [keep-alive runtime + PAL]\n  linux-s390x      Tier 3  IBM zSystems     ELF64 / z/Arch    svc 0 (big-endian)    [keep-alive runtime + PAL]\n  embedded         Tier 3  Generic MCU      Freestanding      lwIP/RTOS weak HAL    [<64K / <8K AV_TINY SRAM]\n  cortex-m         Tier 3  ARM Cortex-M0+   32-bit Thumb-2    SysTick + UART MMIO   [Pico / STM32 · 64B SRAM]\n  riscv32          Tier 3  RISC-V RV32IMAC  32-bit ILP32      rdcycle + UART MMIO   [ESP32-C3/CH32 · 64B SRAM]\n  avr              Tier 3  8-bit AVR RISC   ATmega328P Flash  UART0 + PROGMEM LPM   [Arduino Uno · 32B SRAM]\n\n  Tier 1: Full production Linux servers (CI + release binaries + benchmarks).\n  Tier 2: Official desktop/edge/server targets (CI-tested every push).\n  Tier 3: Mainframes, 32-bit ARM, and freestanding 8/32-bit MCUs.\n\n"
    xor eax, eax
    call printf@PLT
    xor eax, eax
    aret
30: # package:*
    mov rdi, rbx
    lit rsi, "package:list"
    call strcmp@PLT
    test eax, eax
    jnz 31f
    call cmd_package_list
    aret
31: mov rdi, rbx
    lit rsi, "package:sync"
    call strcmp@PLT
    test eax, eax
    jnz 32f
    call cmd_package_sync
    aret
32: mov rdi, rbx
    lit rsi, "package:install"
    call strcmp@PLT
    test eax, eax
    jnz 33f
    call cmd_package_install
    aret
33: mov rdi, rbx
    lit rsi, "package:add"
    call strcmp@PLT
    test eax, eax
    jnz 34f
    cmp qword ptr [rip + g_argc], 3
    jl 331f
    mov rax, [rip + g_argv]
    mov rdi, [rax + 16]
    mov esi, 1
    call manifest_toggle
    lit rdi, "Enabled package in asmvel.packages."
    call info_msg
    xor eax, eax
    aret
331: lit rdi, "Usage: anvil package:add <name>"
    call err_msg
    mov eax, 1
    aret
34: mov rdi, rbx
    lit rsi, "package:remove"
    call strcmp@PLT
    test eax, eax
    jnz 35f
    cmp qword ptr [rip + g_argc], 3
    jl 341f
    mov rax, [rip + g_argv]
    mov rdi, [rax + 16]
    xor esi, esi
    call manifest_toggle
    lit rdi, "Removed package from asmvel.packages."
    call info_msg
    xor eax, eax
    aret
341: lit rdi, "Usage: anvil package:remove <name>"
    call err_msg
    mov eax, 1
    aret
35: mov rdi, rbx
    lit rsi, "package:new"
    call strcmp@PLT
    test eax, eax
    jnz 36f
    call cmd_package_new
    aret
36: mov rdi, rbx
    lit rsi, "package:search"
    call strcmp@PLT
    test eax, eax
    jnz 37f
    call cmd_package_search
    aret
37: mov rdi, rbx
    lit rsi, "package:publish"
    call strcmp@PLT
    test eax, eax
    jnz 38f
    call cmd_package_publish
    aret
38: mov rdi, rbx
    lit rsi, "package:lock"
    call strcmp@PLT
    test eax, eax
    jnz 4f
    call cmd_package_lock
    aret
4:  # view:cache / view:clear
    mov rdi, rbx
    lit rsi, "view:cache"
    call strcmp@PLT
    test eax, eax
    jnz 41f
    call cmd_view_cache
    aret
41: mov rdi, rbx
    lit rsi, "view:clear"
    call strcmp@PLT
    test eax, eax
    jnz 42f
    call cmd_view_clear
    aret
42: mov rdi, rbx
    lit rsi, "registry:build"
    call strcmp@PLT
    test eax, eax
    jnz 43f
    call cmd_registry_build
    aret
43: mov rdi, rbx
    lit rsi, "doc"
    call strcmp@PLT
    test eax, eax
    jnz 5f
    call cmd_doc
    aret
5:  # test / test:unit
    mov rdi, rbx
    lit rsi, "test:unit"
    call strcmp@PLT
    test eax, eax
    jnz 50f
    mov qword ptr [rip + g_include_tests], 1
    call cmd_build
    test eax, eax
    jnz 51f
    lit rax, "build/app"
    mov [rsp], rax
    lit rax, "test:run"
    mov [rsp + 8], rax
    mov qword ptr [rsp + 16], 0
    cmp qword ptr [rip + g_argc], 3
    jl 501f
    mov rcx, [rip + g_argv]
    mov rcx, [rcx + 16]
    mov [rsp + 16], rcx
    mov qword ptr [rsp + 24], 0
501: mov rdi, rsp
    call run_proc
    aret
50: mov rdi, rbx
    lit rsi, "test"
    call strcmp@PLT
    test eax, eax
    jnz 6f
    mov qword ptr [rip + g_include_tests], 1
    call cmd_build
    test eax, eax
    jnz 51f
    # 0) Ensure DB migrations exist on fresh checkouts before running feature tests
    lit rax, "build/app"
    mov [rsp], rax
    lit rax, "migrate"
    mov [rsp + 8], rax
    mov qword ptr [rsp + 16], 0
    mov rdi, rsp
    call run_proc
    # 1) Run built-in pure-assembly unit & in-process E2E test suite (`test:run`)
    lit rax, "build/app"
    mov [rsp], rax
    lit rax, "test:run"
    mov [rsp + 8], rax
    mov qword ptr [rsp + 16], 0
    mov rdi, rsp
    call run_proc
    test eax, eax
    jnz 51f
    # 2) Run external black-box HTTP/TLS/QUIC/S3/SMTP E2E suite if present
    lit rdi, "tests/e2e.py"
    call file_exists
    test eax, eax
    jz 51f
    lit rax, "python3"
    mov [rsp], rax
    lit rax, "tests/e2e.py"
    mov [rsp + 8], rax
    mov qword ptr [rsp + 16], 0
    mov rdi, rsp
    call run_proc
51: aret
6:  # make:*
    mov rdi, rbx
    lit rsi, "make:"
    mov edx, 5
    call strncmp@PLT
    test eax, eax
    jnz 7f
    lea rdi, [rbx + 5]
    call cmd_make
    aret
7:  # Everything else (serve, serve:tls, migrate, route:list, about, ...): build & execvp build/app
    call cmd_build
    test eax, eax
    jnz 79f
    lea r12, [rip + exec_argv]
    lit rax, "build/app"
    mov [r12], rax
    mov r13, 1
    mov r14, [rip + g_argv]
71: cmp r13, [rip + g_argc]
    jae 72f
    mov rax, [r14 + r13*8]
    mov [r12 + r13*8], rax
    inc r13
    jmp 71b
72: mov qword ptr [r12 + r13*8], 0
    lit rdi, "build/app"
    mov rsi, r12
    call execvp@PLT
    lit rdi, "Failed to exec build/app."
    call err_msg
    mov eax, 1
79: aret
