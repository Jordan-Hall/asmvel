# ============================================================================
#  s3.s - Built-in Native S3 / Cloudflare R2 / MinIO Client (packages/storage)
#         Pure x86-64 assembly AWS Signature Version 4 (AWS4-HMAC-SHA256)
#         using hardware SHA-NI SHA-256, HMAC-SHA256, TCP & OpenSSL 3.5 TLS.
#
#  Env vars (Laravel-compatible):
#    FILESYSTEM_DISK=s3
#    AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_DEFAULT_REGION (us-east-1),
#    AWS_BUCKET, AWS_ENDPOINT (optional, e.g. https://<id>.r2.cloudflarestorage.com
#    or http://127.0.0.1:9000), AWS_URL (optional public base URL)
# ============================================================================
.include "asmvel.inc"

.weak av_tls_client_wrap
.weak av_tls_read
.weak av_tls_write_all
.weak av_tls_close
.weak av_storage_active_disk

.equ DISK_ROOT_OFF,     72
.equ DISK_ENDPOINT_OFF, 200
.equ DISK_REGION_OFF,   392
.equ DISK_KEY_OFF,      456
.equ DISK_SECRET_OFF,   584

.equ S3_RX_CAP, 4*1024*1024

.bss
.balign 16
s3_rx_buf:   .skip S3_RX_CAP

.text

# Format UTC time t (rdi) into YYYYMMDDTHHMMSSZ (rsi[17]) and YYYYMMDD (rdx[9])
s3_format_utc:
    push rbx
    push r12
    push r13
    sub rsp, 80                       # [0]=time_t, [8..63]=struct tm
    mov rbx, rsi                      # amz_date[17]
    mov r12, rdx                      # ymd[9]
    mov [rsp], rdi
    lea rdi, [rsp]
    lea rsi, [rsp + 8]
    call gmtime_r@PLT
    # struct tm: tm_sec[0], tm_min[4], tm_hour[8], tm_mday[12], tm_mon[16], tm_year[20]
    mov eax, [rsp + 8 + 20]
    add eax, 1900                     # year
    mov ecx, [rsp + 8 + 16]
    inc ecx                           # month 1..12
    mov r8d, [rsp + 8 + 12]           # day
    mov r9d, [rsp + 8 + 8]            # hour
    mov r10d, [rsp + 8 + 4]           # min
    mov r11d, [rsp + 8 + 0]           # sec
    # snprintf(amz_date, 17, "%04d%02d%02dT%02d%02d%02dZ", ...)
    sub rsp, 32
    mov [rsp], r9d
    mov [rsp + 8], r10d
    mov [rsp + 16], r11d
    mov rdi, rbx
    mov esi, 17
    cstr rdx, "%04d%02d%02dT%02d%02d%02dZ"
    mov ecx, eax
    mov r9d, r8d                      # day
    mov r8d, [rsp + 32 + 8 + 16]
    inc r8d                           # month
    xor eax, eax
    call snprintf@PLT
    add rsp, 32
    # copy first 8 bytes (YYYYMMDD) + NUL into ymd
    mov rax, [rbx]
    mov [r12], rax
    mov byte ptr [r12 + 8], 0
    add rsp, 80
    pop r13
    pop r12
    pop rbx
    ret

# Execute signed AWS SigV4 HTTP(S) S3 request:
# s3_request(rdi = method_cstr, rsi = rel_p, rdx = rel_l, rcx = body_p, r8 = body_l)
# -> rax = HTTP status code (or -1 on network/config error),
#    rdx = resp_body_ptr (in s3_rx_buf), rcx = resp_body_len
s3_request:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 440
    # Stack frame layout (16-byte aligned: 6 pushes + ret = 56; 56 + 440 = 496 % 16 == 0):
    # [0]   method_cstr      [8]   rel_p          [16]  rel_l
    # [24]  body_p           [32]  body_l         [40]  use_tls (0/1)
    # [48]  host_cstr        [56]  port_cstr      [64]  host_hdr_cstr
    # [72]  uri_cstr         [80]  region_cstr    [88]  access_key_cstr
    # [96]  secret_key_cstr  [104] payload_hex[65] (at 104..175)
    # [176] amz_date[24]     [200] ymd[16]        [216] sha_tmp[32]
    # [248] k_tmp1[32]       [280] k_tmp2[32]     [312] sig_hex[65] (312..383)
    # [384] fd               [392] ssl            [400] req_hdr_p
    # [408] req_hdr_l        [416] canon_hex_p    [424] resp_len
    mov [rsp], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    mov [rsp + 24], rcx
    mov [rsp + 32], r8
    mov qword ptr [rsp + 384], -1
    mov qword ptr [rsp + 392], 0

    # 1) Read S3 credentials & config (active registered disk wins over .env!)
    lea rax, [rip + av_storage_active_disk]
    test rax, rax
    jz .Ls3_from_env
    call rax
    test rax, rax
    jz .Ls3_from_env
    mov r15, rax                      # active disk struct
    lea rax, [r15 + DISK_KEY_OFF]
    mov [rsp + 88], rax
    lea rax, [r15 + DISK_SECRET_OFF]
    mov [rsp + 96], rax
    lea rax, [r15 + DISK_REGION_OFF]
    mov [rsp + 80], rax
    lea r12, [r15 + DISK_ROOT_OFF]    # bucket C str
    cmp byte ptr [r12], 0
    je .Ls3_err
    lea rax, [r15 + DISK_ENDPOINT_OFF]
    cmp byte ptr [rax], 0
    je .Ls3_default_aws
    mov rdi, rax
    push rax
    call av_strlen
    mov rdx, rax
    pop rax
    jmp .Ls3_custom_ep

.Ls3_from_env:
    cstr rdi, "AWS_ACCESS_KEY_ID"
    cstr rsi, ""
    call av_env_or
    mov [rsp + 88], rax
    cstr rdi, "AWS_SECRET_ACCESS_KEY"
    cstr rsi, ""
    call av_env_or
    mov [rsp + 96], rax
    cstr rdi, "AWS_DEFAULT_REGION"
    cstr rsi, "us-east-1"
    call av_env_or
    mov [rsp + 80], rax
    cstr rdi, "AWS_BUCKET"
    cstr rsi, ""
    call av_env_or
    mov r12, rax                      # bucket C str
    cmp byte ptr [r12], 0
    je .Ls3_err

    # 2) Parse AWS_ENDPOINT or build default virtual-hosted AWS S3 URL
    cstr rdi, "AWS_ENDPOINT"
    call av_env
    test rdx, rdx
    jnz .Ls3_custom_ep
.Ls3_default_aws:
    # Default: https://<bucket>.s3.<region>.amazonaws.com:443  URI=/<rel>
    mov qword ptr [rsp + 40], 1       # use_tls = 1
    cstr rax, "443"
    mov [rsp + 56], rax
    call av_sb_reset
    mov rdi, r12
    call av_sb_cstr
    cstr rdi, ".s3."
    call av_sb_cstr
    mov rdi, [rsp + 80]
    call av_sb_cstr
    cstr rdi, ".amazonaws.com"
    call av_sb_cstr
    call av_sb_finish
    mov [rsp + 48], rax
    mov [rsp + 64], rax
    # URI = /<rel>
    call av_sb_reset
    mov dil, '/'
    call av_sb_char
    mov rdi, [rsp + 8]
    mov rsi, [rsp + 16]
    call av_sb_mem
    call av_sb_finish
    mov [rsp + 72], rax
    jmp .Ls3_ep_ok

.Ls3_custom_ep:
    # Parse http://host[:port] or https://host[:port], path-style URI = /<bucket>/<rel>
    mov rbx, rax
    mov r13, rdx
    mov qword ptr [rsp + 40], 0
    cstr rax, "80"
    mov [rsp + 56], rax
    mov rdi, rbx
    mov rsi, r13
    cstr rdx, "https://"
    call av_starts_with
    test eax, eax
    jz 1f
    mov qword ptr [rsp + 40], 1
    cstr rax, "443"
    mov [rsp + 56], rax
    add rbx, 8
    sub r13, 8
    jmp 2f
1:  mov rdi, rbx
    mov rsi, r13
    cstr rdx, "http://"
    call av_starts_with
    test eax, eax
    jz 2f
    add rbx, 7
    sub r13, 7
2:  # Strip trailing '/' if any
    test r13, r13
    jz .Ls3_err
    cmp byte ptr [rbx + r13 - 1], '/'
    jne 21f
    dec r13
21: # Save host[:port] as Host header value
    mov rdi, rbx
    mov rsi, r13
    call av_dup
    mov [rsp + 64], rax               # host_hdr_cstr
    # Split host and optional :port
    xor rcx, rcx
3:  cmp rcx, r13
    jae 4f
    cmp byte ptr [rbx + rcx], ':'
    je 31f
    inc rcx
    jmp 3b
31: mov rbp, rcx
    mov rdi, rbx
    mov rsi, rbp
    call av_dup
    mov [rsp + 48], rax               # host_cstr
    lea rdi, [rbx + rbp + 1]
    mov rsi, r13
    sub rsi, rbp
    dec rsi
    call av_dup
    mov [rsp + 56], rax               # port_cstr
    jmp 5f
4:  mov rax, [rsp + 64]
    mov [rsp + 48], rax
5:  # Path-style URI = /<bucket>/<rel>
    call av_sb_reset
    mov dil, '/'
    call av_sb_char
    mov rdi, r12
    call av_sb_cstr
    mov dil, '/'
    call av_sb_char
    mov rdi, [rsp + 8]
    mov rsi, [rsp + 16]
    call av_sb_mem
    call av_sb_finish
    mov [rsp + 72], rax

.Ls3_ep_ok:
    # 3) Timestamp (YYYYMMDDTHHMMSSZ & YYYYMMDD)
    call av_now
    mov rdi, rax
    lea rsi, [rsp + 176]
    lea rdx, [rsp + 200]
    call s3_format_utc

    # 4) SHA-256(payload) -> payload_hex[65]
    mov rdi, [rsp + 24]
    mov rsi, [rsp + 32]
    test rdi, rdi
    jnz 6f
    cstr rdi, ""
    xor esi, esi
6:  lea rdx, [rsp + 216]
    call av_sha256
    lea rdi, [rsp + 216]
    mov esi, 32
    lea rdx, [rsp + 104]
    call av_hex
    mov byte ptr [rsp + 104 + 64], 0

    # 5) Build AWS SigV4 Canonical Request -> SHA-256 -> canon_hex (64 hex chars in arena)
    call av_sb_reset
    mov rdi, [rsp]                    # METHOD
    call av_sb_cstr
    mov dil, 10
    call av_sb_char
    mov rdi, [rsp + 72]               # canonical URI
    call av_sb_cstr
    cstr rdi, "\n\nhost:"
    call av_sb_cstr
    mov rdi, [rsp + 64]               # host[:port]
    call av_sb_cstr
    cstr rdi, "\nx-amz-content-sha256:"
    call av_sb_cstr
    lea rdi, [rsp + 104]
    mov esi, 64
    call av_sb_mem
    cstr rdi, "\nx-amz-date:"
    call av_sb_cstr
    lea rdi, [rsp + 176]
    mov esi, 16
    call av_sb_mem
    cstr rdi, "\n\nhost;x-amz-content-sha256;x-amz-date\n"
    call av_sb_cstr
    lea rdi, [rsp + 104]
    mov esi, 64
    call av_sb_mem
    call av_sb_finish                 # (rax, rdx) = canonical request
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 216]
    call av_sha256
    mov edi, 65
    call av_alloc
    mov [rsp + 416], rax
    lea rdi, [rsp + 216]
    mov esi, 32
    mov rdx, rax
    call av_hex
    mov rax, [rsp + 416]
    mov byte ptr [rax + 64], 0

    # 6) Build String to Sign
    call av_sb_reset
    cstr rdi, "AWS4-HMAC-SHA256\n"
    call av_sb_cstr
    lea rdi, [rsp + 176]
    mov esi, 16
    call av_sb_mem
    mov dil, 10
    call av_sb_char
    lea rdi, [rsp + 200]
    mov esi, 8
    call av_sb_mem
    mov dil, '/'
    call av_sb_char
    mov rdi, [rsp + 80]               # region
    call av_sb_cstr
    cstr rdi, "/s3/aws4_request\n"
    call av_sb_cstr
    mov rdi, [rsp + 416]              # canon_hex
    mov esi, 64
    call av_sb_mem
    call av_sb_finish
    mov r14, rax                      # sts_p
    mov r15, rdx                      # sts_l

    # 7) Derive SigV4 signing key: kDate -> kRegion -> kService -> kSigning -> signature
    call av_sb_reset
    cstr rdi, "AWS4"
    call av_sb_cstr
    mov rdi, [rsp + 96]               # secret key
    call av_sb_cstr
    call av_sb_finish                 # rax="AWS4"+secret, rdx=len
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 200]              # YYYYMMDD
    mov ecx, 8
    lea r8, [rsp + 248]               # kDate
    call av_hmac_sha256
    # kRegion = HMAC(kDate, region)
    mov rdi, [rsp + 80]
    call av_strlen
    mov rcx, rax
    lea rdi, [rsp + 248]
    mov esi, 32
    mov rdx, [rsp + 80]
    lea r8, [rsp + 280]               # kRegion
    call av_hmac_sha256
    # kService = HMAC(kRegion, "s3")
    lea rdi, [rsp + 280]
    mov esi, 32
    strlit rdx, rcx, "s3"
    lea r8, [rsp + 248]               # kService
    call av_hmac_sha256
    # kSigning = HMAC(kService, "aws4_request")
    lea rdi, [rsp + 248]
    mov esi, 32
    strlit rdx, rcx, "aws4_request"
    lea r8, [rsp + 280]               # kSigning
    call av_hmac_sha256
    # sig = HMAC(kSigning, string_to_sign)
    lea rdi, [rsp + 280]
    mov esi, 32
    mov rdx, r14
    mov rcx, r15
    lea r8, [rsp + 216]
    call av_hmac_sha256
    lea rdi, [rsp + 216]
    mov esi, 32
    lea rdx, [rsp + 312]              # sig_hex
    call av_hex
    mov byte ptr [rsp + 312 + 64], 0

    # 8) Build HTTP/1.1 request headers
    call av_sb_reset
    mov rdi, [rsp]                    # METHOD
    call av_sb_cstr
    mov dil, ' '
    call av_sb_char
    mov rdi, [rsp + 72]               # URI
    call av_sb_cstr
    cstr rdi, " HTTP/1.1\r\nHost: "
    call av_sb_cstr
    mov rdi, [rsp + 64]
    call av_sb_cstr
    cstr rdi, "\r\nUser-Agent: Asmvel-S3/2.0\r\nConnection: close\r\nx-amz-date: "
    call av_sb_cstr
    lea rdi, [rsp + 176]
    mov esi, 16
    call av_sb_mem
    cstr rdi, "\r\nx-amz-content-sha256: "
    call av_sb_cstr
    lea rdi, [rsp + 104]
    mov esi, 64
    call av_sb_mem
    cstr rdi, "\r\nAuthorization: AWS4-HMAC-SHA256 Credential="
    call av_sb_cstr
    mov rdi, [rsp + 88]               # access key
    call av_sb_cstr
    mov dil, '/'
    call av_sb_char
    lea rdi, [rsp + 200]
    mov esi, 8
    call av_sb_mem
    mov dil, '/'
    call av_sb_char
    mov rdi, [rsp + 80]               # region
    call av_sb_cstr
    cstr rdi, "/s3/aws4_request, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature="
    call av_sb_cstr
    lea rdi, [rsp + 312]
    mov esi, 64
    call av_sb_mem
    cstr rdi, "\r\nContent-Length: "
    call av_sb_cstr
    mov rdi, [rsp + 32]
    call av_sb_int
    cstr rdi, "\r\n\r\n"
    call av_sb_cstr
    call av_sb_finish
    mov [rsp + 400], rax
    mov [rsp + 408], rdx

    # 9) Connect TCP (+ native TLS 1.3 if https://)
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    mov edx, 15
    call av_tcp_connect
    test rax, rax
    js .Ls3_err
    mov [rsp + 384], rax
    cmp qword ptr [rsp + 40], 0
    je .Ls3_send_tcp
    mov rcx, [rip + av_tls_client_wrap@GOTPCREL]
    test rcx, rcx
    jz .Ls3_close_err
    mov rdi, rax
    mov rsi, [rsp + 48]               # SNI host
    mov edx, 1                        # verify peer cert
    call rcx
    test rax, rax
    jz .Ls3_close_err
    mov [rsp + 392], rax
    # Send headers + body over TLS
    mov rdi, rax
    mov rsi, [rsp + 400]
    mov rdx, [rsp + 408]
    call av_tls_write_all
    cmp qword ptr [rsp + 32], 0
    je .Ls3_read_tls
    mov rdi, [rsp + 392]
    mov rsi, [rsp + 24]
    mov rdx, [rsp + 32]
    call av_tls_write_all
.Ls3_read_tls:
    xor r12d, r12d
11: mov rdi, [rsp + 392]
    lea rsi, [rip + s3_rx_buf]
    add rsi, r12
    mov edx, S3_RX_CAP
    sub edx, r12d
    jle .Ls3_parse
    cmp edx, 16384
    jbe 12f
    mov edx, 16384
12: call av_tls_read
    test eax, eax
    jle .Ls3_parse
    movsxd rax, eax
    add r12, rax
    jmp 11b

.Ls3_send_tcp:
    mov rdi, [rsp + 384]
    mov rsi, [rsp + 400]
    mov rdx, [rsp + 408]
    call av_write_all
    cmp qword ptr [rsp + 32], 0
    je .Ls3_read_tcp
    mov rdi, [rsp + 384]
    mov rsi, [rsp + 24]
    mov rdx, [rsp + 32]
    call av_write_all
.Ls3_read_tcp:
    xor r12d, r12d
13: mov eax, SYS_read
    mov rdi, [rsp + 384]
    lea rsi, [rip + s3_rx_buf]
    add rsi, r12
    mov edx, S3_RX_CAP
    sub edx, r12d
    jle .Ls3_parse
    syscall
    cmp rax, -4
    je 13b
    test rax, rax
    jle .Ls3_parse
    add r12, rax
    jmp 13b

.Ls3_parse:
    mov [rsp + 424], r12
    # Cleanly close TLS & TCP
    mov rdi, [rsp + 392]
    test rdi, rdi
    jz 14f
    call av_tls_close
14: mov rdi, [rsp + 384]
    test rdi, rdi
    js 15f
    mov eax, SYS_close
    syscall
15: # Parse HTTP status line ("HTTP/1.1 200 ...") and split headers/body at "\r\n\r\n"
    mov r12, [rsp + 424]
    cmp r12, 12
    jb .Ls3_err
    lea rdi, [rip + s3_rx_buf + 9]
    mov esi, 3
    call av_atoi
    test edx, edx
    jz .Ls3_err
    mov r13, rax                      # HTTP status code
    lea rdi, [rip + s3_rx_buf]
    mov rsi, r12
    strlit rdx, rcx, "\r\n\r\n"
    call av_find
    test rax, rax
    js 16f
    lea rdx, [rip + s3_rx_buf + 4]
    add rdx, rax                      # body_ptr
    mov rcx, r12
    sub rcx, rax
    sub rcx, 4                        # body_len
    mov rax, r13
    jmp .Ls3_ret
16: mov rax, r13
    xor edx, edx
    xor ecx, ecx
    jmp .Ls3_ret

.Ls3_close_err:
    mov rdi, [rsp + 384]
    test rdi, rdi
    js .Ls3_err
    mov eax, SYS_close
    syscall
.Ls3_err:
    mov rax, -1
    xor edx, edx
    xor ecx, ecx
.Ls3_ret:
    add rsp, 440
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# =============================================== Public S3 Disk Hooks =======
# av_s3_put(rdi=rel_p, rsi=rel_l, rdx=data_p, rcx=data_l) -> rax = 0 ok / -1 err
.globl av_s3_put
av_s3_put:
    sub rsp, 8
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    cstr rdi, "PUT"
    call s3_request
    add rsp, 8
    cmp rax, 200
    jb 8f
    cmp rax, 299
    ja 8f
    xor eax, eax
    ret
8:  mov rax, -1
    ret

# av_s3_get(rdi=rel_p, rsi=rel_l) -> (rax=arena_copy, rdx=len) or (0, 0)
.globl av_s3_get
av_s3_get:
    sub rsp, 8
    mov rdx, rsi
    mov rsi, rdi
    cstr rdi, "GET"
    xor ecx, ecx
    xor r8d, r8d
    call s3_request
    cmp rax, 200
    jne 8f
    mov rdi, rdx
    mov rsi, rcx
    call av_dup
    add rsp, 8
    ret
8:  xor eax, eax
    xor edx, edx
    add rsp, 8
    ret

# av_s3_exists(rdi=rel_p, rsi=rel_l) -> rax = 1 if exists, 0 otherwise
.globl av_s3_exists
av_s3_exists:
    sub rsp, 8
    mov rdx, rsi
    mov rsi, rdi
    cstr rdi, "HEAD"
    xor ecx, ecx
    xor r8d, r8d
    call s3_request
    add rsp, 8
    cmp rax, 200
    sete al
    movzx eax, al
    ret

# av_s3_delete(rdi=rel_p, rsi=rel_l) -> rax = 1 if deleted, 0 otherwise
.globl av_s3_delete
av_s3_delete:
    sub rsp, 8
    mov rdx, rsi
    mov rsi, rdi
    cstr rdi, "DELETE"
    xor ecx, ecx
    xor r8d, r8d
    call s3_request
    add rsp, 8
    cmp rax, 200
    jb 8f
    cmp rax, 299
    ja 8f
    mov eax, 1
    ret
8:  xor eax, eax
    ret

# av_s3_url(rdi=rel_p, rsi=rel_l) -> (rax, rdx) public URL
.globl av_s3_url
av_s3_url:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    cstr rdi, "AWS_URL"
    call av_env
    test rdx, rdx
    jnz 1f
    cstr rdi, "AWS_ENDPOINT"
    call av_env
    test rdx, rdx
    jz 2f
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    mov dil, '/'
    call av_sb_char
    cstr rdi, "AWS_BUCKET"
    cstr rsi, ""
    call av_env_or
    mov rdi, rax
    call av_sb_cstr
    jmp 3f
1:  mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    jmp 3f
2:  cstr rdi, "https://"
    call av_sb_cstr
    cstr rdi, "AWS_BUCKET"
    cstr rsi, ""
    call av_env_or
    mov rdi, rax
    call av_sb_cstr
    cstr rdi, ".s3."
    call av_sb_cstr
    cstr rdi, "AWS_DEFAULT_REGION"
    cstr rsi, "us-east-1"
    call av_env_or
    mov rdi, rax
    call av_sb_cstr
    cstr rdi, ".amazonaws.com"
    call av_sb_cstr
3:  mov dil, '/'
    call av_sb_char
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

# ===================================================== Console Commands =====
command "storage:put", cmd_s3_put, "Upload text/file to active FILESYSTEM_DISK: storage:put <key> <text>"
cmd_s3_put:
    push rbx
    push r12
    sub rsp, 8
    mov edi, 2
    call av_arg
    test rax, rax
    jz 8f
    mov rbx, rax
    mov edi, 3
    call av_arg
    test rax, rax
    jz 8f
    mov r12, rax
    mov rdi, rbx
    call av_strlen
    push rax
    mov rdi, r12
    call av_strlen
    mov rcx, rax
    pop rsi
    mov rdi, rbx
    mov rdx, r12
    call av_storage_write
    test rax, rax
    jnz 8f
    cstr rdi, "  INFO  Stored object.\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
8:  cstr rdi, "  ERROR  storage:put failed.\n"
    call av_eprint_cstr
    mov eax, 1
9:  add rsp, 8
    pop r12
    pop rbx
    ret

command "storage:get", cmd_s3_get, "Download object from active FILESYSTEM_DISK: storage:get <key>"
cmd_s3_get:
    push rbx
    mov edi, 2
    call av_arg
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_storage_get
    test rax, rax
    jz 8f
    mov rdi, 1
    mov rsi, rax
    call av_write_all
    xor eax, eax
    pop rbx
    ret
8:  mov eax, 1
    pop rbx
    ret

command "storage:delete", cmd_s3_del, "Delete object from active FILESYSTEM_DISK: storage:delete <key>"
cmd_s3_del:
    push rbx
    mov edi, 2
    call av_arg
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_storage_delete
    test eax, eax
    jz 8f
    xor eax, eax
    pop rbx
    ret
8:  mov eax, 1
    pop rbx
    ret
