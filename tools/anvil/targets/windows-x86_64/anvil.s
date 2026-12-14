# ============================================================================
#  tools/anvil/targets/windows-x86_64/anvil.s
#  Pure Windows x86-64 (PE/COFF, Win64 ABI) Assembly Anvil CLI (zero C/Python)
#  Build: gcc -Wl,-s -o anvil.exe anvil.s
# ============================================================================
.intel_syntax noprefix

.section .rodata
s_ver:      .asciz "Asmvel anvil 0.4.0 (windows-x86_64 pure assembly)\n"
s_usage:
    .ascii "\nAsmvel anvil v0.4.0 (pure Windows x86-64 assembly CLI)\n\n"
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
s_defsk:    .asciz ".agents\\skills"
sh_sync:    .asciz "if exist .asmvel\\framework\\.git (git -C .asmvel\\framework pull --ff-only) else (mkdir .asmvel 2>nul & git clone --depth 1 https://github.com/Jordan-Hall/asmvel.git .asmvel\\framework)"
sh_plist:   .asciz "type asmvel.packages 2>nul || echo asmvel.packages not found."
fmt_sk:     .asciz "powershell -NoProfile -Command \"$s = if (Test-Path skills) {'skills'} else {'.asmvel/framework/skills'}; New-Item -ItemType Directory -Force -Path '%s' | Out-Null; Copy-Item -Recurse -Force \\\"$s\\*\\\" '%s'\""
fmt_pinst:  .asciz "powershell -NoProfile -Command \"$s='%s'; if ($s -match '^(https?://|git@)') { New-Item -ItemType Directory -Force -Path packages | Out-Null; git -C packages clone --depth 1 $s } else { $p=$s -split '@'; $b=$p[0]; $d='.asmvel/pkg/'+$b; New-Item -ItemType Directory -Force -Path (Split-Path $d) | Out-Null; if ($p.Length -gt 1) { git clone --depth 1 -b $p[1] ('https://'+$b+'.git') $d } else { git clone --depth 1 ('https://'+$b+'.git') $d } }\""
fmt_doc:    .asciz "type packages\\%s\\README.md 2>nul || echo Package README not found."
s_unknown:  .asciz "Unknown command '%s'. Run 'anvil --help' for usage.\n"

.text
.globl main
main:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    # Win64 ABI: 4 pushes + ret = 40 bytes; allocate 1096 -> 1136 (16-byte aligned)
    # [0..31] 32-byte Win64 shadow space, [32..47] stack args, [64..1087] cmd_buf[1024]
    sub rsp, 1096
    mov r12, rcx                      # argc
    mov r13, rdx                      # argv

    cmp r12, 2
    jl .Lusage
    mov rbx, [r13 + 8]                # cmd

    mov rcx, rbx
    lea rdx, [rip + c_list]
    call strcmp
    test eax, eax
    jz .Lusage

    mov rcx, rbx
    lea rdx, [rip + c_h]
    call strcmp
    test eax, eax
    jz .Lusage

    mov rcx, rbx
    lea rdx, [rip + c_help]
    call strcmp
    test eax, eax
    jz .Lusage

    mov rcx, rbx
    lea rdx, [rip + c_ver]
    call strcmp
    test eax, eax
    jz .Lver

    mov rcx, rbx
    lea rdx, [rip + c_vflag]
    call strcmp
    test eax, eax
    jz .Lver

    mov rcx, rbx
    lea rdx, [rip + c_tlist]
    call strcmp
    test eax, eax
    jz .Ltlist

    mov rcx, rbx
    lea rdx, [rip + c_slist]
    call strcmp
    test eax, eax
    jz .Lslist

    mov rcx, rbx
    lea rdx, [rip + c_psync]
    call strcmp
    test eax, eax
    jz .Lpsync

    mov rcx, rbx
    lea rdx, [rip + c_plist]
    call strcmp
    test eax, eax
    jz .Lplist

    mov rcx, rbx
    lea rdx, [rip + c_sinst]
    call strcmp
    test eax, eax
    jz .Lsinst

    mov rcx, rbx
    lea rdx, [rip + c_pinst]
    call strcmp
    test eax, eax
    jz .Lpinst

    mov rcx, rbx
    lea rdx, [rip + c_doc]
    call strcmp
    test eax, eax
    jz .Ldoc

    lea rcx, [rip + s_unknown]
    mov rdx, rbx
    call printf
    mov eax, 1
    jmp .Lret

.Lusage:
    lea rcx, [rip + s_usage]
    call printf
    xor eax, eax
    jmp .Lret
.Lver:
    lea rcx, [rip + s_ver]
    call printf
    xor eax, eax
    jmp .Lret
.Ltlist:
    lea rcx, [rip + s_targets]
    call printf
    xor eax, eax
    jmp .Lret
.Lslist:
    lea rcx, [rip + s_skills]
    call printf
    xor eax, eax
    jmp .Lret
.Lpsync:
    lea rcx, [rip + sh_sync]
    call system
    jmp .Lret
.Lplist:
    lea rcx, [rip + sh_plist]
    call system
    jmp .Lret
.Lsinst:
    lea r9, [rip + s_defsk]
    cmp r12, 3
    jl 1f
    mov r9, [r13 + 16]
1:  mov [rsp + 32], r9                # 5th arg on stack
    lea rcx, [rsp + 64]
    mov edx, 1024
    lea r8, [rip + fmt_sk]
    call snprintf
    lea rcx, [rsp + 64]
    call system
    jmp .Lret
.Lpinst:
    cmp r12, 3
    jl .Lusage
    lea rcx, [rsp + 64]
    mov edx, 1024
    lea r8, [rip + fmt_pinst]
    mov r9, [r13 + 16]
    call snprintf
    lea rcx, [rsp + 64]
    call system
    jmp .Lret
.Ldoc:
    cmp r12, 3
    jl .Lusage
    lea rcx, [rsp + 64]
    mov edx, 1024
    lea r8, [rip + fmt_doc]
    mov r9, [r13 + 16]
    call snprintf
    lea rcx, [rsp + 64]
    call system
.Lret:
    add rsp, 1096
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
