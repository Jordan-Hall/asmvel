# ============================================================================
#  packages/pal/targets/riscv32/pal.s
#  32-bit RISC-V (RV32IMAC) Pure Assembly PAL
#  Targets: ESP32-C3, ESP32-C6, Arduino Nano ESP32-C6, CH32V003 ($0.10 MCU)
#  Zero C, zero libc, zero heap — direct RV32IMAC assembly!
# ============================================================================
.equ UART0_TX, 0x10000000         # Standard NS16550A / QEMU virt / ESP32 UART0 MMIO

.text

### av_pal_write(a0 = fd, a1 = buf_ptr, a2 = len) -> a0 = bytes written
.globl av_pal_write
av_pal_write:
    li   t0, UART0_TX
    mv   t1, a1
    mv   t2, a2
1:  beqz t2, 2f
    lbu  t3, 0(t1)
    sb   t3, 0(t0)
    addi t1, t1, 1
    addi t2, t2, -1
    j    1b
2:  mv   a0, a2
    ret

### av_pal_clock_ns() -> a0 = 32-bit hardware cycle counter (rdcycle)
.globl av_pal_clock_ns
av_pal_clock_ns:
    rdcycle a0
    ret

### av_pal_random(a0 = buf, a1 = len) -> a0 = 0
.globl av_pal_random
av_pal_random:
    rdcycle t0
    li   t1, 0x9E3779B9
1:  beqz a1, 2f
    xor  t0, t0, t1
    srli t0, t0, 3
    sb   t0, 0(a0)
    addi a0, a0, 1
    addi a1, a1, -1
    j    1b
2:  li   a0, 0
    ret
