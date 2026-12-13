// ============================================================================
//  tools/anvil/targets/linux-aarch64/anvil.s
//  Pure ARM64 (AArch64) Linux Assembly Anvil CLI (zero C, zero Python)
//  Build: aarch64-linux-gnu-gcc -no-pie -Wl,-s -o anvil anvil.s
// ============================================================================
.section .note.GNU-stack,"",@progbits

.section .rodata
s_ver:      .asciz "Asmvel anvil 0.1.0 (linux-aarch64 pure assembly)\n"
s_usage:
    .ascii "\nAsmvel anvil v0.1.0 (pure ARM64 assembly CLI)\n\n"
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

.text
.balign 4
.globl main
main:
    stp x29, x30, [sp, #-48]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]
    mov x19, x0                       // argc
    mov x20, x1                       // argv

    cmp x19, #2
    blt .Lusage
    ldr x21, [x20, #8]                // cmd

    mov x0, x21
    adrp x1, c_list
    add x1, x1, :lo12:c_list
    bl strcmp
    cbz w0, .Lusage

    mov x0, x21
    adrp x1, c_h
    add x1, x1, :lo12:c_h
    bl strcmp
    cbz w0, .Lusage

    mov x0, x21
    adrp x1, c_help
    add x1, x1, :lo12:c_help
    bl strcmp
    cbz w0, .Lusage

    mov x0, x21
    adrp x1, c_ver
    add x1, x1, :lo12:c_ver
    bl strcmp
    cbz w0, .Lver

    mov x0, x21
    adrp x1, c_vflag
    add x1, x1, :lo12:c_vflag
    bl strcmp
    cbz w0, .Lver

    mov x0, x21
    adrp x1, c_tlist
    add x1, x1, :lo12:c_tlist
    bl strcmp
    cbz w0, .Ltlist

    mov x0, x21
    adrp x1, c_slist
    add x1, x1, :lo12:c_slist
    bl strcmp
    cbz w0, .Lslist

    mov x0, x21
    adrp x1, c_psync
    add x1, x1, :lo12:c_psync
    bl strcmp
    cbz w0, .Lpsync

    mov x0, x21
    adrp x1, c_plist
    add x1, x1, :lo12:c_plist
    bl strcmp
    cbz w0, .Lplist

    mov x0, x21
    adrp x1, c_sinst
    add x1, x1, :lo12:c_sinst
    bl strcmp
    cbz w0, .Lsinst

    mov x0, x21
    adrp x1, c_pinst
    add x1, x1, :lo12:c_pinst
    bl strcmp
    cbz w0, .Lpinst

    mov x0, x21
    adrp x1, c_doc
    add x1, x1, :lo12:c_doc
    bl strcmp
    cbz w0, .Ldoc

    adrp x0, s_unknown
    add x0, x0, :lo12:s_unknown
    mov x1, x21
    bl printf
    mov w0, #1
    b .Lret

.Lusage:
    adrp x0, s_usage
    add x0, x0, :lo12:s_usage
    bl printf
    mov w0, #0
    b .Lret
.Lver:
    adrp x0, s_ver
    add x0, x0, :lo12:s_ver
    bl printf
    mov w0, #0
    b .Lret
.Ltlist:
    adrp x0, s_targets
    add x0, x0, :lo12:s_targets
    bl printf
    mov w0, #0
    b .Lret
.Lslist:
    adrp x0, s_skills
    add x0, x0, :lo12:s_skills
    bl printf
    mov w0, #0
    b .Lret
.Lpsync:
    adrp x0, sh_sync
    add x0, x0, :lo12:sh_sync
    bl system
    b .Lret
.Lplist:
    adrp x0, sh_plist
    add x0, x0, :lo12:sh_plist
    bl system
    b .Lret
.Lsinst:
    sub sp, sp, #1024
    adrp x22, s_defsk
    add x22, x22, :lo12:s_defsk
    cmp x19, #3
    blt 1f
    ldr x22, [x20, #16]
1:  mov x0, sp
    mov x1, #1024
    adrp x2, fmt_sk
    add x2, x2, :lo12:fmt_sk
    mov x3, x22
    mov x4, x22
    bl snprintf
    mov x0, sp
    bl system
    add sp, sp, #1024
    b .Lret
.Lpinst:
    cmp x19, #3
    blt .Lusage
    sub sp, sp, #1024
    mov x0, sp
    mov x1, #1024
    adrp x2, fmt_pinst
    add x2, x2, :lo12:fmt_pinst
    ldr x3, [x20, #16]
    bl snprintf
    mov x0, sp
    bl system
    add sp, sp, #1024
    b .Lret
.Ldoc:
    cmp x19, #3
    blt .Lusage
    sub sp, sp, #512
    mov x0, sp
    mov x1, #512
    adrp x2, fmt_doc
    add x2, x2, :lo12:fmt_doc
    ldr x3, [x20, #16]
    bl snprintf
    mov x0, sp
    bl system
    add sp, sp, #512
.Lret:
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #48
    ret
