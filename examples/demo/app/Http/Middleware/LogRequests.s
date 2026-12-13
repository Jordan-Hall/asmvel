# app/Http/Middleware/LogRequests.s - onion middleware: time the rest of the pipeline
.include "asmvel.inc"

middleware LogRequests
    push rbx
    push r12
    sub rsp, 40
    mov rbx, rdi                      # next
    call av_now_us
    mov r12, rax
    call rbx                          # $next($request)
    call av_now_us
    sub rax, r12
    mov rdi, rax
    mov rsi, rsp
    call av_itoa
    mov byte ptr [rsp + rax], 'u'
    mov byte ptr [rsp + rax + 1], 's'
    lea rdx, [rax + 2]
    mov rsi, rsp
    cstr rdi, "X-Response-Time"
    call av_add_header
    add rsp, 40
    pop r12
    pop rbx
    ret
