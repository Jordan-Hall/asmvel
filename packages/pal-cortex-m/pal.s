@ ============================================================================
@  packages/pal/targets/cortex-m/pal.s
@  32-bit ARM Cortex-M0+ / M4 (Thumb-2) Pure Assembly PAL
@  Targets: Raspberry Pi Pico (RP2040), STM32F0/F4, Arduino Zero / Due
@  Zero C, zero libc, zero heap — pure ARMv6-M Thumb assembly!
@ ============================================================================
.syntax unified
.thumb

.equ SYST_CVR,  0xE000E018        @ ARM Cortex-M SysTick Current Value Register
.equ UART0_DR,  0x4000C000        @ PL011 / RP2040 / Stellaris UART0 Data Register
.equ UART0_FR,  0x4000C018        @ UART0 Flag Register (bit 5 = TXFF, bit 4 = RXFE)

.text

@@@ av_pal_write(r0 = fd, r1 = buf_ptr, r2 = len) -> r0 = bytes written
.globl av_pal_write
.thumb_func
av_pal_write:
    push {r4, r5, lr}
    mov  r4, r1                   @ ptr
    mov  r5, r2                   @ remaining
    ldr  r3, =UART0_DR
    ldr  r1, =UART0_FR
1:  cmp  r5, #0
    beq  3f
2:  ldr  r0, [r1]
    movs r2, #0x20                @ TXFF bit
    tst  r0, r2
    bne  2b
    ldrb r0, [r4]
    str  r0, [r3]
    adds r4, #1
    subs r5, #1
    b    1b
3:  mov  r0, r2
    pop  {r4, r5, pc}

@@@ av_pal_clock_ns() -> r0 = SysTick 24-bit monotonic tick counter
.globl av_pal_clock_ns
.thumb_func
av_pal_clock_ns:
    ldr  r1, =SYST_CVR
    ldr  r0, [r1]
    bx   lr

@@@ av_pal_random(r0 = buf, r1 = len) -> r0 = 0
.globl av_pal_random
.thumb_func
av_pal_random:
    push {r4, lr}
    ldr  r2, =SYST_CVR
    ldr  r3, [r2]
    ldr  r4, =0x9E3779B9
1:  cmp  r1, #0
    beq  2f
    eors r3, r4
    lsrs r3, r3, #3
    strb r3, [r0]
    adds r0, #1
    subs r1, #1
    b    1b
2:  movs r0, #0
    pop  {r4, pc}
