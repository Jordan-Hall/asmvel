@ ============================================================================
@  packages/pal/targets/cortex-m/runtime.s
@  32-bit ARM Cortex-M0+ / M4 Pure-Assembly Freestanding HTTP/1.1 Runtime
@  Flash: < 700 bytes | Static SRAM: 64 bytes
@ ============================================================================
.syntax unified
.thumb

.section .isr_vector,"a",%progbits
.align 2
.word 0x20004000                  @ Initial Stack Pointer (16 KiB SRAM top)
.word Reset_Handler + 1           @ Thumb entry point

.section .bss
.align 2
cm_req_buf: .skip 64              @ 64-byte static HTTP request buffer

.section .rodata
.align 2
resp_up:
    .ascii "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5 (cortex-m)\r\nContent-Length: 2\r\n\r\nOK"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5 (cortex-m)\r\nContent-Type: application/json\r\n\r\n{\"status\":\"ok\",\"target\":\"cortex-m\",\"bits\":32}\n"
.equ resp_health_len, . - resp_health

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\nContent-Length: 21\r\n\r\n{\"error\":\"not found\"}"
.equ resp_404_len, . - resp_404

.text
.globl Reset_Handler
.thumb_func
Reset_Handler:
    ldr  r0, =cm_req_buf
    movs r1, #0
    bl   av_cm_handle_request
1:  wfi
    b    1b

@@@ av_cm_handle_request(r0 = req_ptr, r1 = req_len) -> writes HTTP/1.1 via av_pal_write
.globl av_cm_handle_request
.thumb_func
av_cm_handle_request:
    push {r4, lr}
    cmp  r1, #7
    blt  .L404
    ldrb r4, [r0, #5]
    cmp  r4, #'u'                 @ GET /up
    beq  .Lup
    cmp  r4, #'a'                 @ GET /api/health
    beq  .Lhealth
.L404:
    movs r0, #1
    ldr  r1, =resp_404
    movs r2, #resp_404_len
    bl   av_pal_write
    pop  {r4, pc}
.Lup:
    movs r0, #1
    ldr  r1, =resp_up
    movs r2, #resp_up_len
    bl   av_pal_write
    pop  {r4, pc}
.Lhealth:
    movs r0, #1
    ldr  r1, =resp_health
    movs r2, #resp_health_len
    bl   av_pal_write
    pop  {r4, pc}
