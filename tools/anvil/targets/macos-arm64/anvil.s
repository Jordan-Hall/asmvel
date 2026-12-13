// ============================================================================
//  tools/anvil/targets/macos-arm64/anvil.s
//  Pure Apple Silicon (macOS ARM64) Mach-O Assembly Anvil CLI (zero C/Python)
//  Build: clang -arch arm64 -o anvil anvil.s
// ============================================================================
.section __TEXT,__cstring
s_ver:      .asciz "Asmvel anvil 0.1.0 (macos-arm64 pure assembly)\n"
s_usage:
    .ascii "\nAsmvel anvil v0.1.0 (pure Apple Silicon ARM64 assembly CLI)\n\n"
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
.balign 4
.globl _main
_main:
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
    adrp x1, c_list@PAGE
    add x1, x1, c_list@PAGEOFF
    bl _strcmp
    cbz w0, .Lusage

    mov x0, x21
    adrp x1, c_h@PAGE
    add x1, x1, c_h@PAGEOFF
    bl _strcmp
    cbz w0, .Lusage

    mov x0, x21
    adrp x1, c_help@PAGE
    add x1, x1, c_help@PAGEOFF
    bl _strcmp
    cbz w0, .Lusage

    mov x0, x21
    adrp x1, c_ver@PAGE
    add x1, x1, c_ver@PAGEOFF
    bl _strcmp
    cbz w0, .Lver

    mov x0, x21
    adrp x1, c_vflag@PAGE
    add x1, x1, c_vflag@PAGEOFF
    bl _strcmp
    cbz w0, .Lver

    mov x0, x21
    adrp x1, c_tlist@PAGE
    add x1, x1, c_tlist@PAGEOFF
    bl _strcmp
    cbz w0, .Ltlist

    mov x0, x21
    adrp x1, c_slist@PAGE
    add x1, x1, c_slist@PAGEOFF
    bl _strcmp
    cbz w0, .Lslist

    mov x0, x21
    adrp x1, c_psync@PAGE
    add x1, x1, c_psync@PAGEOFF
    bl _strcmp
    cbz w0, .Lpsync

    mov x0, x21
    adrp x1, c_plist@PAGE
    add x1, x1, c_plist@PAGEOFF
    bl _strcmp
    cbz w0, .Lplist

    mov x0, x21
    adrp x1, c_sinst@PAGE
    add x1, x1, c_sinst@PAGEOFF
    bl _strcmp
    cbz w0, .Lsinst

    mov x0, x21
    adrp x1, c_pinst@PAGE
    add x1, x1, c_pinst@PAGEOFF
    bl _strcmp
    cbz w0, .Lpinst

    mov x0, x21
    adrp x1, c_doc@PAGE
    add x1, x1, c_doc@PAGEOFF
    bl _strcmp
    cbz w0, .Ldoc

    // Darwin ARM64 variadic printf passes varargs on the stack!
    sub sp, sp, #16
    str x21, [sp]
    adrp x0, s_unknown@PAGE
    add x0, x0, s_unknown@PAGEOFF
    bl _printf
    add sp, sp, #16
    mov w0, #1
    b .Lret

.Lusage:
    adrp x0, s_usage@PAGE
    add x0, x0, s_usage@PAGEOFF
    bl _printf
    mov w0, #0
    b .Lret
.Lver:
    adrp x0, s_ver@PAGE
    add x0, x0, s_ver@PAGEOFF
    bl _printf
    mov w0, #0
    b .Lret
.Ltlist:
    adrp x0, s_targets@PAGE
    add x0, x0, s_targets@PAGEOFF
    bl _printf
    mov w0, #0
    b .Lret
.Lslist:
    adrp x0, s_skills@PAGE
    add x0, x0, s_skills@PAGEOFF
    bl _printf
    mov w0, #0
    b .Lret
.Lpsync:
    adrp x0, sh_sync@PAGE
    add x0, x0, sh_sync@PAGEOFF
    bl _system
    b .Lret
.Lplist:
    adrp x0, sh_plist@PAGE
    add x0, x0, sh_plist@PAGEOFF
    bl _system
    b .Lret
.Lsinst:
    sub sp, sp, #1040
    adrp x22, s_defsk@PAGE
    add x22, x22, s_defsk@PAGEOFF
    cmp x19, #3
    blt 1f
    ldr x22, [x20, #16]
1:  stp x22, x22, [sp]                // Darwin ARM64 varargs on stack
    add x0, sp, #16
    mov x1, #1024
    adrp x2, fmt_sk@PAGE
    add x2, x2, fmt_sk@PAGEOFF
    bl _snprintf
    add x0, sp, #16
    bl _system
    add sp, sp, #1040
    b .Lret
.Lpinst:
    cmp x19, #3
    blt .Lusage
    sub sp, sp, #1040
    ldr x22, [x20, #16]
    str x22, [sp]                     // Darwin ARM64 vararg on stack
    add x0, sp, #16
    mov x1, #1024
    adrp x2, fmt_pinst@PAGE
    add x2, x2, fmt_pinst@PAGEOFF
    bl _snprintf
    add x0, sp, #16
    bl _system
    add sp, sp, #1040
    b .Lret
.Ldoc:
    cmp x19, #3
    blt .Lusage
    sub sp, sp, #528
    ldr x22, [x20, #16]
    str x22, [sp]
    add x0, sp, #16
    mov x1, #512
    adrp x2, fmt_doc@PAGE
    add x2, x2, fmt_doc@PAGEOFF
    bl _snprintf
    add x0, sp, #16
    bl _system
    add sp, sp, #528
.Lret:
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #48
    ret
