# ============================================================================
#  tools/anvil/targets/macos-x86_64/anvil.s
#  Pure macOS Intel x86-64 Mach-O Assembly Anvil CLI (zero C, zero Python)
#  Build: clang -arch x86_64 -o anvil anvil.s
# ============================================================================
.intel_syntax noprefix

.section __TEXT,__cstring
s_ver:      .asciz "Asmvel anvil 0.4.0 (macos-x86_64 pure assembly)\n"
s_usage:
    .ascii "\nAsmvel anvil v0.4.0 (pure macOS x86-64 assembly CLI)\n\n"
    .ascii "  version                       Show anvil version\n"
    .ascii "  target:list                   List cross-platform PAL & embedded targets\n"
    .ascii "  skill:list                    List built-in AI coding agent skills\n"
    .ascii "  skill:install [dir]           Install Asmvel skills (default: .agents/skills)\n"
    .ascii "  package:sync                  Fetch/update framework packages via git\n"
    .ascii "  package:list                  Show active asmvel.packages manifest\n"
    .ascii "  package:install <spec> [name] Install github.com/owner/repo[@ref] or git URL\n"
    .asciz "  doc <package>                 Display package README documentation\n\n"
s_targets:
    .ascii "\n  TARGET           ABI / FORMAT      I/O ENGINE            PAL BACKEND\n"
    .ascii "  -----------------------------------------------------------------------------------\n"
    .ascii "  linux-x86_64     ELF64 / SysV      epoll + syscalls      packages/pal/targets/linux-x86_64\n"
    .ascii "  linux-aarch64    ELF64 / AAPCS64   epoll + svc #0        packages/pal/targets/linux-aarch64\n"
    .ascii "  linux-riscv64    ELF64 / LP64D     epoll + ecall         packages/pal/targets/linux-riscv64\n"
    .ascii "  macos-x86_64     Mach-O / SysV     kqueue + libSystem    packages/pal/targets/macos-x86_64\n"
    .ascii "  macos-arm64      Mach-O / AAPCS64  kqueue + libSystem    packages/pal/targets/macos-arm64\n"
    .ascii "  windows-x86_64   PE-COFF / Win64   WSAPoll + Winsock2    packages/pal/targets/windows-x86_64\n"
    .asciz "  embedded         Freestanding      lwIP/RTOS weak HAL    packages/pal/targets/embedded\n\n"
s_skills:
    .ascii "\n  SKILL             DESCRIPTION\n"
    .ascii "  -----------------------------------------------------------------------------\n"
    .ascii "  asmvel            Core framework, macros, routing, Asmvel ORM, AOT views, anvil\n"
    .ascii "  asmvel-debug      AI-first diagnostics (ai:diagnose), crash & RIP triage\n"
    .ascii "  asmvel-packages   Modular assembly packages & direct github.com/owner/repo imports\n"
    .asciz "  asmvel-rpc        JSON-RPC 2.0, Protobuf v3, HTTP/2 gRPC, HTTP/3 QUIC\n\n"

c_list:     .asciz "list"
c_h:        .asciz "-h"
c_help:     .asciz "--help"
c_ver:      .asciz "version"
c_vflag:    .asciz "--version"
c_tlist:    .asciz "target:list"
c_slist:    .asciz "skill:list"
c_sinst:    .asciz "skill:install"
c_psync:    .asciz "package:sync"
c_plist:    .asciz "package:list"
c_pinst:    .asciz "package:install"
c_doc:      .asciz "doc"
s_defsk:    .asciz ".agents/skills"
sh_sync:    .asciz "if [ -d .asmvel/framework/.git ]; then git -C .asmvel/framework pull --ff-only; else mkdir -p .asmvel && git clone --depth 1 https://github.com/Jordan-Hall/asmvel.git .asmvel/framework; fi"
sh_plist:   .asciz "cat asmvel.packages 2>/dev/null || echo 'asmvel.packages not found.'"
fmt_sk:     .asciz "src=skills; [ -d \"$src\" ] || src=.asmvel/framework/skills; mkdir -p '%s' && cp -r \"$src\"/* '%s'/"
fmt_pinst:  .asciz "spec='%s'; case \"$spec\" in http://*|https://*|git@*|/*|.*) mkdir -p packages && git -C packages clone --depth 1 \"$spec\" ;; *) base=\"${spec%%@*}\"; ref=\"${spec#*@}\"; mkdir -p \".asmvel/pkg/$(dirname \"$base\")\"; if [ \"$ref\" != \"$spec\" ]; then git clone --depth 1 -b \"$ref\" \"https://$base.git\" \".asmvel/pkg/$base\"; else git clone --depth 1 \"https://$base.git\" \".asmvel/pkg/$base\"; fi ;; esac"
fmt_doc:    .asciz "cat 'packages/%s/README.md' 2>/dev/null || echo 'Package README not found.'"
s_unknown:  .asciz "Unknown command '%s'. Run 'anvil --help' for usage.\n"

.section __TEXT,__text
.globl _main
_main:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 1032                     # 4 pushes + ret = 40; + 1032 = 1072 (16-byte aligned)
    mov r12, rdi                      # argc
    mov r13, rsi                      # argv

    cmp r12, 2
    jl .Lusage
    mov rbx, [r13 + 8]                # cmd

    mov rdi, rbx
    lea rsi, [rip + c_list]
    call _strcmp
    test eax, eax
    jz .Lusage

    mov rdi, rbx
    lea rsi, [rip + c_h]
    call _strcmp
    test eax, eax
    jz .Lusage

    mov rdi, rbx
    lea rsi, [rip + c_help]
    call _strcmp
    test eax, eax
    jz .Lusage

    mov rdi, rbx
    lea rsi, [rip + c_ver]
    call _strcmp
    test eax, eax
    jz .Lver

    mov rdi, rbx
    lea rsi, [rip + c_vflag]
    call _strcmp
    test eax, eax
    jz .Lver

    mov rdi, rbx
    lea rsi, [rip + c_tlist]
    call _strcmp
    test eax, eax
    jz .Ltlist

    mov rdi, rbx
    lea rsi, [rip + c_slist]
    call _strcmp
    test eax, eax
    jz .Lslist

    mov rdi, rbx
    lea rsi, [rip + c_psync]
    call _strcmp
    test eax, eax
    jz .Lpsync

    mov rdi, rbx
    lea rsi, [rip + c_plist]
    call _strcmp
    test eax, eax
    jz .Lplist

    mov rdi, rbx
    lea rsi, [rip + c_sinst]
    call _strcmp
    test eax, eax
    jz .Lsinst

    mov rdi, rbx
    lea rsi, [rip + c_pinst]
    call _strcmp
    test eax, eax
    jz .Lpinst

    mov rdi, rbx
    lea rsi, [rip + c_doc]
    call _strcmp
    test eax, eax
    jz .Ldoc

    lea rdi, [rip + s_unknown]
    mov rsi, rbx
    xor eax, eax
    call _printf
    mov eax, 1
    jmp .Lret

.Lusage:
    lea rdi, [rip + s_usage]
    xor eax, eax
    call _printf
    xor eax, eax
    jmp .Lret
.Lver:
    lea rdi, [rip + s_ver]
    xor eax, eax
    call _printf
    xor eax, eax
    jmp .Lret
.Ltlist:
    lea rdi, [rip + s_targets]
    xor eax, eax
    call _printf
    xor eax, eax
    jmp .Lret
.Lslist:
    lea rdi, [rip + s_skills]
    xor eax, eax
    call _printf
    xor eax, eax
    jmp .Lret
.Lpsync:
    lea rdi, [rip + sh_sync]
    call _system
    jmp .Lret
.Lplist:
    lea rdi, [rip + sh_plist]
    call _system
    jmp .Lret
.Lsinst:
    lea rcx, [rip + s_defsk]
    cmp r12, 3
    jl 1f
    mov rcx, [r13 + 16]
1:  mov rdi, rsp
    mov esi, 1024
    lea rdx, [rip + fmt_sk]
    mov r8, rcx
    xor eax, eax
    call _snprintf
    mov rdi, rsp
    call _system
    jmp .Lret
.Lpinst:
    cmp r12, 3
    jl .Lusage
    mov rdi, rsp
    mov esi, 1024
    lea rdx, [rip + fmt_pinst]
    mov rcx, [r13 + 16]
    xor eax, eax
    call _snprintf
    mov rdi, rsp
    call _system
    jmp .Lret
.Ldoc:
    cmp r12, 3
    jl .Lusage
    mov rdi, rsp
    mov esi, 1024
    lea rdx, [rip + fmt_doc]
    mov rcx, [r13 + 16]
    xor eax, eax
    call _snprintf
    mov rdi, rsp
    call _system
.Lret:
    add rsp, 1032
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
