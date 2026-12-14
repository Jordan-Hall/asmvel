# ============================================================================
#  packages/pal/targets/embedded/runtime.s
#  Freestanding / Embedded / RTOS Pure-Assembly HTTP/1.1 Runtime
#  Zero syscalls, zero libc, zero heap, <64 KiB static SRAM (AV_EMBEDDED=1).
#
#  Board/lwIP/Zephyr firmware feeds incoming TCP bytes into:
#    rax = av_emb_http_dispatch(rdi=req_p, rsi=req_l, rdx=out_p, rcx=out_cap)
#  Returns exact HTTP/1.1 response byte count written into out_p.
# ============================================================================
.intel_syntax noprefix
.pushsection .note.GNU-stack,"",@progbits
.popsection

.section .rodata
emb_resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.1.0 (embedded)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 45\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"embedded\",\"sram\":60}"
.equ emb_resp_up_len, . - emb_resp_up

emb_resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.1.0 (embedded)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ emb_resp_404_len, . - emb_resp_404

emb_p_up: .ascii "GET /up "

.text
### Freestanding pure-assembly HTTP/1.1 request dispatcher (zero syscalls/heap).
# av_emb_http_dispatch(rdi=req_p, rsi=req_l, rdx=out_p, rcx=out_cap) -> rax = resp_len
.globl av_emb_http_dispatch
av_emb_http_dispatch:
    push rdi
    push rsi
    push rdx
    push rcx
    cmp rsi, 8
    jb .Lemb_404
    lea r8, [rip + emb_p_up]
    mov r9, [rdi]
    cmp r9, [r8]
    jne .Lemb_404
    lea rsi, [rip + emb_resp_up]
    mov rax, emb_resp_up_len
    jmp .Lemb_copy
.Lemb_404:
    lea rsi, [rip + emb_resp_404]
    mov rax, emb_resp_404_len
.Lemb_copy:
    pop rcx                           # out_cap
    pop rdi                           # out_p
    add rsp, 16                       # discard saved req_l, req_p
    cmp rax, rcx
    jbe 1f
    mov rax, rcx
1:  mov rcx, rax
    cld
    rep movsb
    ret
