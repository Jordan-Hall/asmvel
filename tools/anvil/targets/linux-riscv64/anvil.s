# ============================================================================
#  tools/anvil/targets/linux-riscv64/anvil.s
#  Pure RISC-V 64 (RV64GC) Linux Assembly Anvil CLI (zero C, zero Python)
#  Build: riscv64-linux-gnu-gcc -no-pie -Wl,-s -o anvil anvil.s
# ============================================================================
.section .note.GNU-stack,"",@progbits

.section .rodata
s_ver:      .asciz "Asmvel anvil 0.1.0 (linux-riscv64 pure assembly)\n"
s_usage:
    .ascii "\nAsmvel anvil v0.1.0 (pure RISC-V 64 assembly CLI)\n\n"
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
    addi sp, sp, -48
    sd ra, 40(sp)
    sd s0, 32(sp)
    sd s1, 24(sp)
    sd s2, 16(sp)
    sd s3, 8(sp)
    mv s0, a0                         # argc
    mv s1, a1                         # argv

    li t0, 2
    blt s0, t0, .Lusage
    ld s2, 8(s1)                      # cmd

    mv a0, s2
    lla a1, c_list
    call strcmp
    beqz a0, .Lusage

    mv a0, s2
    lla a1, c_h
    call strcmp
    beqz a0, .Lusage

    mv a0, s2
    lla a1, c_help
    call strcmp
    beqz a0, .Lusage

    mv a0, s2
    lla a1, c_ver
    call strcmp
    beqz a0, .Lver

    mv a0, s2
    lla a1, c_vflag
    call strcmp
    beqz a0, .Lver

    mv a0, s2
    lla a1, c_tlist
    call strcmp
    beqz a0, .Ltlist

    mv a0, s2
    lla a1, c_slist
    call strcmp
    beqz a0, .Lslist

    mv a0, s2
    lla a1, c_psync
    call strcmp
    beqz a0, .Lpsync

    mv a0, s2
    lla a1, c_plist
    call strcmp
    beqz a0, .Lplist

    mv a0, s2
    lla a1, c_sinst
    call strcmp
    beqz a0, .Lsinst

    mv a0, s2
    lla a1, c_pinst
    call strcmp
    beqz a0, .Lpinst

    mv a0, s2
    lla a1, c_doc
    call strcmp
    beqz a0, .Ldoc

    lla a0, s_unknown
    mv a1, s2
    call printf
    li a0, 1
    j .Lret

.Lusage:
    lla a0, s_usage
    call printf
    li a0, 0
    j .Lret
.Lver:
    lla a0, s_ver
    call printf
    li a0, 0
    j .Lret
.Ltlist:
    lla a0, s_targets
    call printf
    li a0, 0
    j .Lret
.Lslist:
    lla a0, s_skills
    call printf
    li a0, 0
    j .Lret
.Lpsync:
    lla a0, sh_sync
    call system
    j .Lret
.Lplist:
    lla a0, sh_plist
    call system
    j .Lret
.Lsinst:
    addi sp, sp, -1024
    lla s3, s_defsk
    li t0, 3
    blt s0, t0, 1f
    ld s3, 16(s1)
1:  mv a0, sp
    li a1, 1024
    lla a2, fmt_sk
    mv a3, s3
    mv a4, s3
    call snprintf
    mv a0, sp
    call system
    addi sp, sp, 1024
    j .Lret
.Lpinst:
    li t0, 3
    blt s0, t0, .Lusage
    addi sp, sp, -1024
    mv a0, sp
    li a1, 1024
    lla a2, fmt_pinst
    ld a3, 16(s1)
    call snprintf
    mv a0, sp
    call system
    addi sp, sp, 1024
    j .Lret
.Ldoc:
    li t0, 3
    blt s0, t0, .Lusage
    addi sp, sp, -512
    mv a0, sp
    li a1, 512
    lla a2, fmt_doc
    ld a3, 16(s1)
    call snprintf
    mv a0, sp
    call system
    addi sp, sp, 512
.Lret:
    ld s3, 8(sp)
    ld s2, 16(sp)
    ld s1, 24(sp)
    ld s0, 32(sp)
    ld ra, 40(sp)
    addi sp, sp, 48
    ret
