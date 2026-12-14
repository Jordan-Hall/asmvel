# ============================================================================
#  packages/pal/targets/linux-s390x/pal.s
#  Pure IBM zSystems (s390x 64-bit big-endian) Linux PAL — raw svc 0, zero C
# ============================================================================
.section .note.GNU-stack,"",@progbits

.equ SYS_read,          3
.equ SYS_write,         4
.equ SYS_close,         6
.equ SYS_clock_gettime, 260
.equ SYS_getrandom,     349

.text
.balign 4

# av_pal_read(r2=fd, r3=buf, r4=len) -> r2
.globl av_pal_read
av_pal_read:
    lghi %r1, SYS_read
    svc 0
    br %r14

# av_pal_write(r2=fd, r3=buf, r4=len) -> r2
.globl av_pal_write
av_pal_write:
    lghi %r1, SYS_write
    svc 0
    br %r14

# av_pal_close(r2=fd) -> r2
.globl av_pal_close
av_pal_close:
    lghi %r1, SYS_close
    svc 0
    br %r14

# av_pal_random(r2=buf, r3=len) -> r2
.globl av_pal_random
av_pal_random:
    lghi %r4, 0
    lghi %r1, SYS_getrandom
    svc 0
    br %r14

# av_pal_clock_ns() -> r2 = monotonic ns
.globl av_pal_clock_ns
av_pal_clock_ns:
    aghi %r15, -32
    lghi %r2, 1                       # CLOCK_MONOTONIC
    lgr %r3, %r15
    lghi %r1, SYS_clock_gettime
    svc 0
    lg %r2, 0(%r15)                   # tv_sec
    lg %r3, 8(%r15)                   # tv_nsec
    msgfi %r2, 1000000000
    agr %r2, %r3
    aghi %r15, 32
    br %r14
