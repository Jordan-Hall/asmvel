.include "common.inc"

.text
# ============================================================== usage / main
afn print_usage
    lit rdi, "\nAsmvel artisan (compiled native x86-64 CLI)\n\n  build                         Assemble enabled packages & app into build/app\n  serve                         Build, then serve HTTP/1.1 (prefork + epoll)\n  serve:tls                     Build, then serve HTTPS natively (OpenSSL 3, zero Go)\n  serve:grpc                    Build, then serve HTTP/2 (h2c) gRPC + Protobuf\n  view:cache                    Compile all Blade templates AOT to x86-64 machine code\n  view:clear                    Remove AOT compiled views\n  test                          Run the end-to-end test suite\n\n  Targets (cross-platform PAL — set ASMVEL_TARGET=<triple>):\n  target:list                   List OS/ISA targets (Linux, macOS, Windows, Embedded)\n\n  Packages (git-backed):\n  package:list                  List active packages, deps, and libraries\n  package:sync                  Fetch/update framework packages via git (asmvel.packages)\n  package:install <url> [name]  Install a package from a git repository\n  package:add <name>            Enable a package in asmvel.packages\n  package:remove <name>         Disable a package in asmvel.packages\n  package:new <name>            Scaffold a new package under packages/<name>\n\n  Generators (support nested paths like Admin/UserController):\n  make:controller Name          make:middleware Name      make:model Name\n  make:migration name           make:view dotted.name     make:job Name\n  make:event Name               make:listener Name        make:mail Name\n  make:command Name             make:seeder Name\n\n  Any other command builds and runs build/app <command>:\n"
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
2:  # build
    mov rdi, rbx
    lit rsi, "build"
    call strcmp@PLT
    test eax, eax
    jnz 3f
    call cmd_build
    test eax, eax
    jnz 21f
    lit rdi, "Built build/app."
    call info_msg
    xor eax, eax
21: aret
3:  # target:list
    mov rdi, rbx
    lit rsi, "target:list"
    call strcmp@PLT
    test eax, eax
    jnz 30f
    lit rdi, "\n  TARGET           ABI / FORMAT      I/O ENGINE            PAL BACKEND & STATUS\n  -----------------------------------------------------------------------------------\n  linux-x86_64     ELF64 / SysV      epoll + syscalls      packages/pal/targets/linux-x86_64   [full runtime]\n  linux-aarch64    ELF64 / AAPCS64   epoll + svc #0        packages/pal/targets/linux-aarch64  [PAL ready]\n  linux-riscv64    ELF64 / LP64D     epoll + ecall         packages/pal/targets/linux-riscv64  [PAL ready]\n  macos-x86_64     Mach-O / SysV     kqueue + libSystem    packages/pal/targets/macos-x86_64   [PAL ready]\n  macos-arm64      Mach-O / AAPCS64  kqueue + libSystem    packages/pal/targets/macos-arm64    [PAL ready]\n  windows-x86_64   PE-COFF / Win64   WSAPoll + Winsock2    packages/pal/targets/windows-x86_64 [PAL ready]\n  embedded         Freestanding      lwIP/RTOS weak HAL    packages/pal/targets/embedded       [PAL + <64K SRAM]\n\n  Set ASMVEL_TARGET=<target> (and -defsym AV_EMBEDDED=1 for <64 KiB static SRAM).\n\n"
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
331: lit rdi, "Usage: artisan package:add <name>"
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
341: lit rdi, "Usage: artisan package:remove <name>"
    call err_msg
    mov eax, 1
    aret
35: mov rdi, rbx
    lit rsi, "package:new"
    call strcmp@PLT
    test eax, eax
    jnz 4f
    call cmd_package_new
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
    jnz 5f
    call cmd_view_clear
    aret
5:  # test
    mov rdi, rbx
    lit rsi, "test"
    call strcmp@PLT
    test eax, eax
    jnz 6f
    call cmd_build
    test eax, eax
    jnz 51f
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
