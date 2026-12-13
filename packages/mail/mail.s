# mail.s - Mail facade: MIME messages, quoted-printable HTML bodies, and the
# "log" (default) and "smtp" mailers.
#
#   MAIL_MAILER        log | smtp | array (array = build only, keep nothing)
#   MAIL_HOST / MAIL_PORT            SMTP server (default 127.0.0.1:2525)
#   MAIL_USERNAME / MAIL_PASSWORD    AUTH PLAIN when a username is set
#   MAIL_FROM_ADDRESS / MAIL_FROM_NAME
#   MAIL_EHLO_DOMAIN   (default localhost)   MAIL_TIMEOUT seconds (default 30)
#
# Encryption (SMTPS on 465 or STARTTLS on 587) is done by the Go sidecar:
#   build/asmvel-tls smtp-relay   (see tls/main.go) and point MAIL_HOST/PORT at it.
#
# Header injection: the subject and from-name always go out as RFC 2047
# base64 encoded-words, and addresses with spaces, CR/LF, <>, quotes, commas
# and the like are refused, so no caller value can start a new header line.
.include "asmvel.inc"

.weak av_tls_client_wrap
.weak av_tls_read
.weak av_tls_write_all
.weak av_tls_close

.set RBUF, 8192

.bss
.balign 8
m_to_p:    .quad 0
m_to_l:    .quad 0
m_subj_p:  .quad 0
m_subj_l:  .quad 0
m_html_p:  .quad 0
m_html_l:  .quad 0
m_from_p:  .quad 0
m_from_l:  .quad 0
m_fd:      .quad 0
m_ssl:     .quad 0
m_rlen:    .quad 0
m_tbuf:    .skip 64          # struct tm
m_date:    .skip 64
m_rbuf:    .skip RBUF
.globl av_mail_sent
av_mail_sent: .quad 0       # messages accepted by the mailer (array driver counts too)

.text

# ------------------------------------------------------------------ public --
# rax = 0 sent / -1 failed  <- av_mail_send(rdi = to p, rsi = to l,
#                                           rdx = subject p, rcx = subject l,
#                                           r8 = html p, r9 = html l)
.globl av_mail_send
av_mail_send:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40
    mov [rip + m_to_p], rdi
    mov [rip + m_to_l], rsi
    mov [rip + m_subj_p], rdx
    mov [rip + m_subj_l], rcx
    mov [rip + m_html_p], r8
    mov [rip + m_html_l], r9
    call addr_ok
    test eax, eax
    jz .Lms_badto

    cstr rdi, "MAIL_FROM_ADDRESS"
    call av_env
    test rax, rax
    jnz 1f
    lea rax, [rip + def_from]
    mov edx, 17
1:  mov [rip + m_from_p], rax
    mov [rip + m_from_l], rdx
    mov rdi, rax
    mov rsi, rdx
    call addr_ok
    test eax, eax
    jz .Lms_badfrom

    # From name -> base64 (rbx, r12)
    cstr rdi, "MAIL_FROM_NAME"
    call av_env
    test rax, rax
    jnz 1f
    cstr rdi, "APP_NAME"
    call av_env
    test rax, rax
    jnz 1f
    lea rax, [rip + def_name]
    mov edx, 6
1:  mov rdi, rax
    mov rsi, rdx
    xor edx, edx
    call av_b64_encode
    mov rbx, rax
    mov r12, rdx
    # Subject -> base64 (r13, r14)
    mov rdi, [rip + m_subj_p]
    mov rsi, [rip + m_subj_l]
    xor edx, edx
    call av_b64_encode
    mov r13, rax
    mov r14, rdx
    # body -> quoted-printable (r15, rbp)
    mov rdi, [rip + m_html_p]
    mov rsi, [rip + m_html_l]
    call qp_encode
    mov r15, rax
    mov rbp, rdx
    # Message-ID
    mov edi, 16
    call av_random_hex
    mov [rsp], rax
    mov [rsp + 8], rdx
    # Date: RFC 5322, always GMT
    call av_now
    mov [rsp + 16], rax
    lea rdi, [rsp + 16]
    lea rsi, [rip + m_tbuf]
    call gmtime_r@PLT
    lea rdi, [rip + m_date]
    mov esi, 64
    lea rdx, [rip + date_fmt]
    lea rcx, [rip + m_tbuf]
    call strftime@PLT
    mov [rsp + 24], rax

    call av_sb_reset
    cstr rdi, "Date: "
    call av_sb_cstr
    lea rdi, [rip + m_date]
    mov rsi, [rsp + 24]
    call av_sb_mem
    cstr rdi, "\r\nFrom: =?utf-8?B?"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    cstr rdi, "?= <"
    call av_sb_cstr
    mov rdi, [rip + m_from_p]
    mov rsi, [rip + m_from_l]
    call av_sb_mem
    cstr rdi, ">\r\nTo: "
    call av_sb_cstr
    mov rdi, [rip + m_to_p]
    mov rsi, [rip + m_to_l]
    call av_sb_mem
    cstr rdi, "\r\nSubject: =?utf-8?B?"
    call av_sb_cstr
    mov rdi, r13
    mov rsi, r14
    call av_sb_mem
    cstr rdi, "?=\r\nMessage-ID: <"
    call av_sb_cstr
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_sb_mem
    mov edi, '@'
    call av_sb_char
    mov rdi, [rip + m_from_p]           # domain of the sender
    mov rsi, [rip + m_from_l]
    mov al, '@'
    mov rcx, rsi
    mov rdx, rdi
    repne scasb
    mov rsi, rcx
    call av_sb_mem
    cstr rdi, ">\r\nMIME-Version: 1.0\r\nContent-Type: text/html; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n"
    call av_sb_cstr
    mov rdi, r15
    mov rsi, rbp
    call av_sb_mem
    cstr rdi, "\r\n"
    call av_sb_cstr
    call av_sb_finish
    mov rbx, rax                        # the whole message, CRLF line endings
    mov r12, rdx

    cstr rdi, "MAIL_MAILER"
    call av_env
    mov r13, rax
    mov r14, rdx
    test rax, rax
    jz .Lms_log
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "log"
    mov ecx, 3
    call av_streq
    test eax, eax
    jnz .Lms_log
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "smtp"
    mov ecx, 4
    call av_streq
    test eax, eax
    jnz .Lms_smtp
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "array"
    mov ecx, 5
    call av_streq
    test eax, eax
    jnz .Lms_ok
    cstr rdi, "error"
    strlit rsi, rdx, "mail: unknown MAIL_MAILER"
    call av_log
    jmp .Lms_fail

.Lms_log:
    cstr rdi, "storage/logs/mail.log"
    mov rsi, rbx
    mov rdx, r12
    call av_append_file
    cstr rdi, "storage/logs/mail.log"
    strlit rsi, rdx, "\r\n"
    call av_append_file
    jmp .Lms_ok
.Lms_smtp:
    mov rdi, rbx
    mov rsi, r12
    call smtp_send
    test eax, eax
    jnz .Lms_fail
.Lms_ok:
    inc qword ptr [rip + av_mail_sent]
    xor eax, eax
    jmp .Lms_ret
.Lms_badto:
    cstr rdi, "error"
    strlit rsi, rdx, "mail: refused an invalid recipient address"
    call av_log
    jmp .Lms_fail
.Lms_badfrom:
    cstr rdi, "error"
    strlit rsi, rdx, "mail: MAIL_FROM_ADDRESS is not a valid address"
    call av_log
.Lms_fail:
    mov rax, -1
.Lms_ret:
    add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Mail::to($to)->send(new Mailable): render a view as the HTML body.
# rax = 0 / -1  <- av_mail_view(rdi = to p, rsi = to l, rdx = subject C string, rcx = view name)
.globl av_mail_view
av_mail_view:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rcx
    call av_render
    mov r14, rax
    mov [rsp], rdx
    mov rdi, r13
    call av_strlen
    mov rcx, rax
    mov rdx, r13
    mov rdi, rbx
    mov rsi, r12
    mov r8, r14
    mov r9, [rsp]
    call av_mail_send
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------- addresses --
# eax = 1 if (rdi, rsi) is a bare address we are willing to put in a header
# and an SMTP command: local@domain, printable ASCII, no specials.
addr_ok:
    test rsi, rsi
    jz 8f
    cmp rsi, 254
    ja 8f
    cmp byte ptr [rdi], '@'
    je 8f
    cmp byte ptr [rdi + rsi - 1], '@'
    je 8f
    xor ecx, ecx
    xor r8d, r8d
1:  cmp rcx, rsi
    jae 3f
    movzx eax, byte ptr [rdi + rcx]
    cmp al, 0x20
    jbe 8f
    cmp al, 0x7f
    jae 8f
    lea rdx, [rip + addr_bad]
2:  movzx r9d, byte ptr [rdx]
    test r9d, r9d
    jz 4f
    cmp eax, r9d
    je 8f
    inc rdx
    jmp 2b
4:  cmp al, '@'
    jne 5f
    inc r8d
5:  inc rcx
    jmp 1b
3:  xor eax, eax
    cmp r8d, 1
    sete al
    ret
8:  xor eax, eax
    ret

# ------------------------------------------------------- quoted-printable --
# (rax, rdx) = RFC 2045 quoted-printable of (rdi, rsi): CRLF line endings,
# lines <= 76 chars with soft breaks, trailing blanks and a leading '.' encoded.
qp_encode:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rsi*4 + 16]
    call av_alloc
    mov r13, rax
    mov rdi, rax                        # dst
    xor ecx, ecx                        # i
    xor r9d, r9d                        # column
    lea r11, [rip + hexdigits_uc]
1:  cmp rcx, r12
    jae 9f
    movzx eax, byte ptr [rbx + rcx]
    cmp al, 13
    jne 2f
    lea rdx, [rcx + 1]
    cmp rdx, r12
    jae 2f
    cmp byte ptr [rbx + rdx], 10
    jne 2f
    inc rcx                             # CRLF in the source: treat as LF
    mov al, 10
2:  cmp al, 10
    jne 3f
    mov word ptr [rdi], 0x0a0d
    add rdi, 2
    xor r9d, r9d
    inc rcx
    jmp 1b
3:  mov r10d, 1                         # r10 = need 1 (literal) or 3 (=XX)
    cmp al, '='
    je 5f
    cmp al, ' '
    je 4f
    cmp al, 9
    je 4f
    cmp al, 33
    jb 5f
    cmp al, 126
    ja 5f
    jmp 6f
4:  lea rdx, [rcx + 1]                  # blank: encode if it ends a line
    cmp rdx, r12
    jae 5f
    movzx edx, byte ptr [rbx + rdx]
    cmp dl, 10
    je 5f
    cmp dl, 13
    je 5f
    jmp 6f
5:  mov r10d, 3
6:  lea rdx, [r9 + r10]
    cmp rdx, 75
    jbe 7f
    mov byte ptr [rdi], '='             # soft line break
    mov word ptr [rdi + 1], 0x0a0d
    add rdi, 3
    xor r9d, r9d
7:  test r9d, r9d
    jnz 8f
    cmp al, '.'
    jne 8f
    mov r10d, 3
8:  cmp r10d, 1
    jne 10f
    mov [rdi], al
    inc rdi
    inc r9d
    inc rcx
    jmp 1b
10: mov byte ptr [rdi], '='
    mov edx, eax
    shr edx, 4
    movzx edx, byte ptr [r11 + rdx]
    mov [rdi + 1], dl
    and eax, 15
    movzx eax, byte ptr [r11 + rax]
    mov [rdi + 2], al
    add rdi, 3
    add r9d, 3
    inc rcx
    jmp 1b
9:  mov byte ptr [rdi], 0
    mov rax, r13
    mov rdx, rdi
    sub rdx, r13
    pop r13
    pop r12
    pop rbx
    ret

# -------------------------------------------------------------------- SMTP --
# rax = 0 / -1  <- smtp_send(rdi = message, rsi = len)
smtp_send:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 112                        # [0] hints(48) [48] res [56] timeval(16) [72] host [80] port
    mov rbx, rdi
    mov r12, rsi
    mov qword ptr [rip + m_rlen], 0
    mov qword ptr [rip + m_fd], -1
    # host/port as C strings
    cstr rdi, "MAIL_HOST"
    call av_env
    test rax, rax
    jnz 1f
    lea rax, [rip + def_host]
    mov edx, 9
1:  mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov [rsp + 72], rax
    cstr rdi, "MAIL_PORT"
    call av_env
    test rax, rax
    jnz 1f
    lea rax, [rip + def_port]
    mov edx, 4
1:  mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov [rsp + 80], rax
    xor eax, eax
    mov [rsp], rax
    mov [rsp + 8], rax
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    mov [rsp + 32], rax
    mov [rsp + 40], rax
    mov dword ptr [rsp + 8], 1          # ai_socktype = SOCK_STREAM
    mov rdi, [rsp + 72]
    mov rsi, [rsp + 80]
    lea rdx, [rsp]
    lea rcx, [rsp + 48]
    call getaddrinfo@PLT
    test eax, eax
    jnz .Lss_noresolve
    cstr rdi, "MAIL_TIMEOUT"
    mov esi, 30
    call av_env_int
    mov [rsp + 56], rax
    mov qword ptr [rsp + 64], 0
    mov r13, [rsp + 48]                 # walk the addrinfo list
2:  test r13, r13
    jz 4f
    mov edi, [r13 + 4]
    mov esi, [r13 + 8]
    or esi, 0x80000                     # SOCK_CLOEXEC
    mov edx, [r13 + 12]
    call socket@PLT
    test eax, eax
    js 3f
    mov r14d, eax
    mov edi, eax
    mov esi, 1                          # SOL_SOCKET
    mov edx, 20                         # SO_RCVTIMEO
    lea rcx, [rsp + 56]
    mov r8d, 16
    call setsockopt@PLT
    mov edi, r14d
    mov esi, 1
    mov edx, 21                         # SO_SNDTIMEO
    lea rcx, [rsp + 56]
    mov r8d, 16
    call setsockopt@PLT
    mov edi, r14d
    mov rsi, [r13 + 24]
    mov edx, [r13 + 16]
    call connect@PLT
    test eax, eax
    jz 5f
    mov edi, r14d
    call close@PLT
3:  mov r13, [r13 + 40]
    jmp 2b
5:  mov [rip + m_fd], r14
4:  mov rdi, [rsp + 48]
    call freeaddrinfo@PLT
    cmp qword ptr [rip + m_fd], 0
    jl .Lss_noconnect
    mov qword ptr [rip + m_ssl], 0
    # Determine MAIL_ENCRYPTION: "smtps"/"ssl" (1) | "starttls"/"tls" (2) | none (0)
    xor r15d, r15d                    # enc_mode
    cstr rdi, "MAIL_ENCRYPTION"
    call av_env
    test rdx, rdx
    jz .Lss_enc_done
    mov r13, rax
    mov r14, rdx
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "smtps"
    call av_streq_cstr
    test eax, eax
    jnz .Lss_enc_smtps
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "ssl"
    call av_streq_cstr
    test eax, eax
    jnz .Lss_enc_smtps
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "starttls"
    call av_streq_cstr
    test eax, eax
    jnz .Lss_enc_stls
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "tls"
    call av_streq_cstr
    test eax, eax
    jz .Lss_enc_done
.Lss_enc_stls:
    mov r15d, 2
    jmp .Lss_enc_done
.Lss_enc_smtps:
    mov r15d, 1
.Lss_enc_done:
    mov [rsp + 80], r15               # save enc_mode
    cmp r15d, 1
    jne .Lss_greet
    call smtp_upgrade_tls
    test eax, eax
    jnz .Lss_fail
.Lss_greet:
    # 220 greeting
    mov edi, 2
    call smtp_expect
    test eax, eax
    jnz .Lss_fail
    # EHLO
    call smtp_send_ehlo
    test eax, eax
    jnz .Lss_fail
    # If STARTTLS: send STARTTLS, expect 220, wrap in TLS, re-send EHLO
    cmp qword ptr [rsp + 80], 2
    jne .Lss_auth
    call av_sb_reset
    cstr rdi, "STARTTLS"
    call av_sb_cstr
    call smtp_cmd
    test eax, eax
    jnz .Lss_fail
    call smtp_upgrade_tls
    test eax, eax
    jnz .Lss_fail
    call smtp_send_ehlo
    test eax, eax
    jnz .Lss_fail
.Lss_auth:
    # AUTH PLAIN base64("\0user\0pass")
    cstr rdi, "MAIL_USERNAME"
    call av_env
    test rdx, rdx
    jz 6f
    mov r13, rax
    mov r14, rdx
    cstr rdi, "MAIL_PASSWORD"
    call av_env
    mov [rsp + 88], rax
    mov [rsp + 96], rdx
    call av_sb_reset
    xor edi, edi
    call av_sb_char
    mov rdi, r13
    mov rsi, r14
    call av_sb_mem
    xor edi, edi
    call av_sb_char
    mov rdi, [rsp + 88]
    mov rsi, [rsp + 96]
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    xor edx, edx
    call av_b64_encode
    mov r13, rax
    mov r14, rdx
    call av_sb_reset
    cstr rdi, "AUTH PLAIN "
    call av_sb_cstr
    mov rdi, r13
    mov rsi, r14
    call av_sb_mem
    call smtp_cmd
    test eax, eax
    jnz .Lss_fail
6:  # envelope
    call av_sb_reset
    cstr rdi, "MAIL FROM:<"
    call av_sb_cstr
    mov rdi, [rip + m_from_p]
    mov rsi, [rip + m_from_l]
    call av_sb_mem
    mov edi, '>'
    call av_sb_char
    call smtp_cmd
    test eax, eax
    jnz .Lss_fail
    call av_sb_reset
    cstr rdi, "RCPT TO:<"
    call av_sb_cstr
    mov rdi, [rip + m_to_p]
    mov rsi, [rip + m_to_l]
    call av_sb_mem
    mov edi, '>'
    call av_sb_char
    call smtp_cmd
    test eax, eax
    jnz .Lss_fail
    call av_sb_reset
    cstr rdi, "DATA"
    call av_sb_cstr
    mov r15d, 3                         # expect 354
    call smtp_cmd_class
    test eax, eax
    jnz .Lss_fail
    # the message, dot-stuffed (a line starting with '.' gets another '.')
    call av_sb_reset
    xor r13d, r13d
    mov r14d, 1                         # at line start
7:  cmp r13, r12
    jae 8f
    movzx edi, byte ptr [rbx + r13]
    test r14d, r14d
    jz 9f
    cmp edi, '.'
    jne 9f
    call av_sb_char
    movzx edi, byte ptr [rbx + r13]
9:  xor r14d, r14d
    cmp edi, 10
    sete r14b
    call av_sb_char
    inc r13
    jmp 7b
8:  cstr rdi, "."
    call av_sb_cstr
    call smtp_cmd
    test eax, eax
    jnz .Lss_fail
    call av_sb_reset
    cstr rdi, "QUIT"
    call av_sb_cstr
    call smtp_cmd                       # 221; the message is already accepted
    xor ebx, ebx
    jmp .Lss_close

.Lss_noresolve:
    cstr rdi, "error"
    strlit rsi, rdx, "mail: cannot resolve MAIL_HOST"
    call av_log
    mov rax, -1
    jmp .Lss_ret
.Lss_noconnect:
    cstr rdi, "error"
    strlit rsi, rdx, "mail: cannot connect to MAIL_HOST:MAIL_PORT"
    call av_log
    mov rax, -1
    jmp .Lss_ret
.Lss_fail:
    mov rbx, -1
.Lss_close:
    mov rdi, [rip + m_ssl]
    test rdi, rdi
    jz 1f
    call av_tls_close
    mov qword ptr [rip + m_ssl], 0
1:  mov rdi, [rip + m_fd]
    call close@PLT
    mov rax, rbx
.Lss_ret:
    add rsp, 112
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Send EHLO <MAIL_EHLO_DOMAIN> -> eax = 0 ok / -1 fail
smtp_send_ehlo:
    sub rsp, 8
    call av_sb_reset
    cstr rdi, "EHLO "
    call av_sb_cstr
    cstr rdi, "MAIL_EHLO_DOMAIN"
    call av_env
    test rax, rax
    jnz 1f
    lea rax, [rip + def_ehlo]
    mov edx, 9
1:  mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    call smtp_cmd
    add rsp, 8
    ret

# Upgrade m_fd to native OpenSSL TLS (honors MAIL_TLS_INSECURE=true) -> eax = 0 ok / -1 fail
smtp_upgrade_tls:
    push rbx
    push r12
    sub rsp, 8
    cstr rdi, "MAIL_HOST"
    lea rsi, [rip + def_host]
    call av_env_or
    mov rbx, rax                      # SNI host
    mov r12d, 1                       # verify peer by default
    cstr rdi, "MAIL_TLS_INSECURE"
    call av_env
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "true"
    call av_streq_cstr
    test eax, eax
    jz 1f
    xor r12d, r12d
1:  mov rdi, [rip + m_fd]
    mov rsi, rbx
    mov edx, r12d
    call av_tls_client_wrap
    test rax, rax
    jz 8f
    mov [rip + m_ssl], rax
    xor eax, eax
    jmp 9f
8:  cstr rdi, "error"
    strlit rsi, rdx, "mail: TLS handshake failed"
    call av_log
    mov eax, -1
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# send the string builder contents + CRLF, then expect a 2xx reply. eax = 0 / -1
smtp_cmd:
    push r15
    mov r15d, 2
    call smtp_cmd_class
    pop r15
    ret

# same, expecting reply class r15d (2 or 3)
smtp_cmd_class:
    push rbx
    push r12
    sub rsp, 8
    cstr rdi, "\r\n"
    call av_sb_cstr
    call av_sb_finish
    mov rbx, rax
    mov r12, rdx
    mov rdi, [rip + m_ssl]
    test rdi, rdi
    jz 1f
    mov rsi, rbx
    mov rdx, r12
    call av_tls_write_all
    test rax, rax
    js 8f
    jmp 2f
1:  test r12, r12
    jz 2f
    mov rdi, [rip + m_fd]
    mov rsi, rbx
    mov rdx, r12
    mov ecx, 0x4000                     # MSG_NOSIGNAL
    call send@PLT
    test rax, rax
    jle 8f
    add rbx, rax
    sub r12, rax
    jmp 1b
2:  mov edi, r15d
    call smtp_expect
    jmp 9f
8:  cstr rdi, "error"
    strlit rsi, rdx, "mail: SMTP write failed"
    call av_log
    mov eax, -1
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# read one (possibly multi-line) reply; eax = 0 if its code is class edi, else -1
smtp_expect:
    push rbx
    push r12
    sub rsp, 8
    mov ebx, edi
1:  lea rdi, [rip + m_rbuf]             # a complete line buffered?
    mov rcx, [rip + m_rlen]
    test rcx, rcx
    jz 3f
    mov al, 10
    mov rdx, rdi
    repne scasb
    jne 3f
    mov r12, rdi
    sub r12, rdx                        # r12 = line length incl. LF
    lea rdi, [rip + m_rbuf]
    xor eax, eax
    cmp r12, 4
    jb 2f
    movzx eax, byte ptr [rdi + 3]
2:  push rax
    sub rsp, 8
    movzx ecx, byte ptr [rdi]           # reply class digit
    mov [rsp], rcx
    lea rsi, [rdi + r12]                # consume the line
    mov rdx, [rip + m_rlen]
    sub rdx, r12
    mov [rip + m_rlen], rdx
    call memmove@PLT
    mov rcx, [rsp]
    add rsp, 8
    pop rax
    cmp al, '-'
    je 1b                               # continuation line
    sub ecx, '0'
    cmp ecx, ebx
    jne 7f
    xor eax, eax
    jmp 9f
3:  mov rcx, [rip + m_rlen]
    cmp rcx, RBUF
    jae 8f
    mov rdi, [rip + m_ssl]
    test rdi, rdi
    jz 31f
    lea rsi, [rip + m_rbuf]
    add rsi, rcx
    mov edx, RBUF
    sub rdx, rcx
    call av_tls_read
    test eax, eax
    jle 8f
    movsxd rax, eax
    add [rip + m_rlen], rax
    jmp 1b
31: mov rdi, [rip + m_fd]
    lea rsi, [rip + m_rbuf]
    add rsi, rcx
    mov edx, RBUF
    sub rdx, rcx
    call read@PLT
    test rax, rax
    jle 8f
    add [rip + m_rlen], rax
    jmp 1b
7:  cstr rdi, "error"
    strlit rsi, rdx, "mail: SMTP server rejected a command"
    call av_log
    mov eax, -1
    jmp 9f
8:  cstr rdi, "error"
    strlit rsi, rdx, "mail: SMTP read failed or timed out"
    call av_log
    mov eax, -1
9:  add rsp, 8
    pop r12
    pop rbx
    ret

.section .rodata
def_from:   .asciz "hello@example.com"
def_name:   .asciz "Asmvel"
def_host:   .asciz "127.0.0.1"
def_port:   .asciz "2525"
def_ehlo:   .asciz "localhost"
date_fmt:   .asciz "%a, %d %b %Y %H:%M:%S +0000"
addr_bad:   .asciz "<>()[]\\,;:\""
hexdigits_uc: .ascii "0123456789ABCDEF"
