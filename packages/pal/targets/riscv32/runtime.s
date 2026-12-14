# ============================================================================
#  packages/pal/targets/riscv32/runtime.s
#  32-bit RISC-V (RV32IMAC) Freestanding Pure-Assembly HTTP/1.1 Runtime
#  Flash: < 700 bytes | Static SRAM: 64 bytes (fits ESP32-C3 & CH32V003!)
# ============================================================================
.section .bss
.balign 4
rv32_req_buf: .skip 64

.section .rodata
.balign 4
resp_up:
    .ascii "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5 (riscv32)\r\nContent-Length: 2\r\n\r\nOK"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5 (riscv32)\r\nContent-Type: application/json\r\n\r\n{\"status\":\"ok\",\"target\":\"riscv32\",\"bits\":32}\n"
.equ resp_health_len, . - resp_health

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\nContent-Length: 21\r\n\r\n{\"error\":\"not found\"}"
.equ resp_404_len, . - resp_404

.text
.globl _start
_start:
    la   a0, rv32_req_buf
    li   a1, 0
    call av_rv32_handle_request
1:  j    1b

### av_rv32_handle_request(a0 = req_ptr, a1 = req_len) -> writes HTTP/1.1 response
.globl av_rv32_handle_request
av_rv32_handle_request:
    addi sp, sp, -16
    sw   ra, 12(sp)
    li   t0, 7
    blt  a1, t0, .L404
    lbu  t1, 5(a0)
    li   t0, 'u'
    beq  t1, t0, .Lup
    li   t0, 'a'
    beq  t1, t0, .Lhealth
.L404:
    li   a0, 1
    la   a1, resp_404
    li   a2, resp_404_len
    call av_pal_write
    j    .Ldone
.Lup:
    li   a0, 1
    la   a1, resp_up
    li   a2, resp_up_len
    call av_pal_write
    j    .Ldone
.Lhealth:
    li   a0, 1
    la   a1, resp_health
    li   a2, resp_health_len
    call av_pal_write
.Ldone:
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret
