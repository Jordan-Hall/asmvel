# ============================================================================
#  packages/pal/targets/embedded/pal.s
#  Freestanding / Embedded / RTOS Platform Abstraction Layer (no-MMU, zero
#  fork, zero dynamic heap, <64 KiB static SRAM profile via -defsym AV_EMBEDDED=1).
#
#  Board / RTOS firmware (lwIP, Zephyr, FreeRTOS, STM32/RP2040/ESP32/RISC-V)
#  provides strong definitions for the weak hooks below:
#    av_emb_net_read(fd, buf, len)   -> bytes read or <0
#    av_emb_net_write(fd, buf, len)  -> bytes written or <0
#    av_emb_net_close(fd)            -> 0
#    av_emb_clock_s()                -> unix epoch seconds
#    av_emb_entropy(buf, len)        -> 0 on success
# ============================================================================
.intel_syntax noprefix
.pushsection .note.GNU-stack,"",@progbits
.popsection

.weak av_emb_net_read
.weak av_emb_net_write
.weak av_emb_net_close
.weak av_emb_fs_open
.weak av_emb_fs_mkdir
.weak av_emb_fs_unlink
.weak av_emb_fs_rename
.weak av_emb_clock_s
.weak av_emb_clock_ns
.weak av_emb_entropy

.section .rodata
pal_target_str: .asciz "embedded (freestanding/RTOS/lwIP, static SRAM <64 KiB, zero fork/heap)"

.text

.globl av_pal_target_name
av_pal_target_name:
    lea rax, [rip + pal_target_str]
    ret

.globl av_pal_read
av_pal_read:
    lea rax, [rip + av_emb_net_read]
    test rax, rax
    jz 1f
    jmp rax
1:  mov rax, -38                      # -ENOSYS
    ret

.globl av_pal_write
av_pal_write:
    lea rax, [rip + av_emb_net_write]
    test rax, rax
    jz 1f
    jmp rax
1:  mov rax, -38
    ret

.globl av_pal_close
av_pal_close:
    lea rax, [rip + av_emb_net_close]
    test rax, rax
    jz 1f
    jmp rax
1:  xor eax, eax
    ret

.globl av_pal_now
av_pal_now:
    lea rax, [rip + av_emb_clock_s]
    test rax, rax
    jz 1f
    jmp rax
1:  xor eax, eax
    ret

.globl av_pal_open
av_pal_open:
    lea rax, [rip + av_emb_fs_open]
    test rax, rax
    jz 1f
    jmp rax
1:  mov rax, -38
    ret

.globl av_pal_mkdir
av_pal_mkdir:
    lea rax, [rip + av_emb_fs_mkdir]
    test rax, rax
    jz 1f
    jmp rax
1:  mov rax, -38
    ret

.globl av_pal_unlink
av_pal_unlink:
    lea rax, [rip + av_emb_fs_unlink]
    test rax, rax
    jz 1f
    jmp rax
1:  mov rax, -38
    ret

.globl av_pal_rename
av_pal_rename:
    lea rax, [rip + av_emb_fs_rename]
    test rax, rax
    jz 1f
    jmp rax
1:  mov rax, -38
    ret

.globl av_pal_clock_ns
av_pal_clock_ns:
    lea rax, [rip + av_emb_clock_ns]
    test rax, rax
    jz 1f
    jmp rax
1:  xor eax, eax
    ret

.globl av_pal_random
av_pal_random:
    lea rax, [rip + av_emb_entropy]
    test rax, rax
    jz 1f
    jmp rax
1:  mov rax, -38
    ret
