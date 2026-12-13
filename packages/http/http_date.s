# ============================================================================
#  http_date.s - RFC 9110 §5.6.7 HTTP-date formatting & 3-format parsing
#    - IMF-fixdate:  "Sun, 06 Nov 1994 08:49:37 GMT"
#    - obsolete RFC 850: "Sunday, 06-Nov-94 08:49:37 GMT"
#    - ANSI C asctime(): "Sun Nov  6 08:49:37 1994"
# ============================================================================
.include "asmvel.inc"

.bss
.balign 8
date_buf:      .skip 48

.data
.balign 8
date_last_sec: .quad -1
date_len:      .quad 0

.section .rodata
http_date_fmt: .asciz "%a, %d %b %Y %H:%M:%S GMT"
fmt_rfc850:    .asciz "%A, %d-%b-%y %H:%M:%S GMT"
fmt_asctime:   .asciz "%a %b %e %H:%M:%S %Y"

.text

# Format Unix timestamp rdi as IMF-fixdate (RFC 9110 §5.6.7) into rsi[48] -> rax = len
.globl av_http_date
av_http_date:
    push rbx
    sub rsp, 80                       # [0] time_t, [8..71] struct tm (aligned: 1 push + 80 + ret = 96)
    mov [rsp], rdi
    mov rbx, rsi
    mov rdi, rsp
    lea rsi, [rsp + 8]
    call gmtime_r@PLT
    mov rdi, rbx
    mov esi, 48
    lea rdx, [rip + http_date_fmt]
    lea rcx, [rsp + 8]
    call strftime@PLT
    add rsp, 80
    pop rbx
    ret

# Refresh cached per-second Date header string -> (rax = ptr, rdx = len)
.globl av_cached_http_date
av_cached_http_date:
    sub rsp, 8
    call av_now
    cmp rax, [rip + date_last_sec]
    je 1f
    mov [rip + date_last_sec], rax
    mov rdi, rax
    lea rsi, [rip + date_buf]
    call av_http_date
    mov [rip + date_len], rax
1:  lea rax, [rip + date_buf]
    mov rdx, [rip + date_len]
    add rsp, 8
    ret

# Parse HTTP-date slice (rdi, rsi) in any of the 3 RFC 9110 §5.6.7 formats
# -> rax = Unix timestamp (>=0) on success, -1 on invalid date
.globl av_parse_http_date
av_parse_http_date:
    push rbx
    push r12
    sub rsp, 168                      # [0..79] NUL-terminated copy, [80..159] struct tm
    test rdi, rdi
    jz 8f
    test rsi, rsi
    jz 8f
    cmp rsi, 78
    ja 8f
    mov r12, rsi
    mov rcx, rsi
    mov rsi, rdi
    mov rdi, rsp
    rep movsb
    mov byte ptr [rsp + r12], 0
    # Try 1: IMF-fixdate
    lea rbx, [rip + http_date_fmt]
    call try_strptime
    test rax, rax
    jns 9f
    # Try 2: obsolete RFC 850
    lea rbx, [rip + fmt_rfc850]
    call try_strptime
    test rax, rax
    jns 9f
    # Try 3: ANSI C asctime()
    lea rbx, [rip + fmt_asctime]
    call try_strptime
    test rax, rax
    jns 9f
8:  mov rax, -1
9:  add rsp, 168
    pop r12
    pop rbx
    ret

# Internal helper: rsp+8 = date string, rsp+88 = struct tm, rbx = fmt -> rax = epoch or -1
try_strptime:
    sub rsp, 8
    # Zero struct tm (64 bytes at rsp + 8 + 8 + 80 = rsp + 96)
    lea rdi, [rsp + 96]
    xor eax, eax
    mov ecx, 8
    rep stosq
    lea rdi, [rsp + 16]               # NUL-terminated date copy from caller frame
    mov rsi, rbx
    lea rdx, [rsp + 96]
    call strptime@PLT
    test rax, rax
    jz 8f
    # Require trailing whitespace only
1:  movzx ecx, byte ptr [rax]
    test cl, cl
    jz 2f
    cmp cl, ' '
    je 11f
    cmp cl, 9
    jne 8f
11: inc rax
    jmp 1b
2:  lea rdi, [rsp + 96]
    call timegm@PLT
    add rsp, 8
    ret
8:  mov rax, -1
    add rsp, 8
    ret
