# ============================================================================
#  http3.s - Full Native RFC 9114 HTTP/3 + RFC 9204 QPACK over OpenSSL 3.5 QUIC
#            (RFC 9000 / RFC 9001, 100% pure x86-64 assembly, zero Go!)
#
#  Co-hosted automatically on UDP TLS_PORT when `serve:tls` starts (with
#  automatic `Alt-Svc: h3=":<port>"; ma=86400`), or standalone via `serve:h3`.
# ============================================================================
.include "asmvel.inc"

.weak av_sha256
.weak av_b64_encode

.equ SSL_FILETYPE_PEM,            1
.equ SSL_CTRL_SET_GROUPS_LIST,    92
.equ SSL_TLSEXT_ERR_OK,           0
.equ SSL_TLSEXT_ERR_NOACK,        3
.equ SSL_INCOMING_STREAM_ACCEPT,  1
.equ SSL_STREAM_FLAG_UNI,         1
.equ SSL_STREAM_TYPE_BIDI,        3
.equ H3_RX_CAP,                   1048576
.equ H3_HDR_CAP,                  16384

.data
.balign 8
.globl av_h3_port
av_h3_port:    .quad 0
h3_arena_mark: .quad 0
h3_one:        .long 1

.bss
.balign 16
h3_rx_buf:     .skip H3_RX_CAP
h3_hdr_buf:    .skip H3_HDR_CAP
h3_body_buf:   .skip H3_RX_CAP

.section .rodata
h3_def_cert:   .asciz "storage/tls/dev.crt"
h3_def_key:    .asciz "storage/tls/dev.key"
h3_pq_groups:  .asciz "X25519MLKEM768:X25519:P-256"
h3_alpn_proto: .byte 2, 'h', '3'
h3_alpn_end:
# HTTP/3 Control Stream (uni stream type 0x00) + SETTINGS frame (type 0x04, len 4:
#   QPACK_MAX_TABLE_CAPACITY(0x01)=0, QPACK_BLOCKED_STREAMS(0x07)=0)
h3_ctrl_init:
    .byte 0x00, 0x04, 0x04, 0x01, 0x00, 0x07, 0x00
h3_ctrl_init_end:

# RFC 9204 Appendix A: QPACK Static Table (indices 0..98 -> {name_cstr, val_cstr})
.macro qst n, v
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lqn\@: .asciz "\n"
    .Lqv\@: .asciz "\v"
    .popsection
    .quad .Lqn\@, .Lqv\@
.endm

.balign 8
qpack_static:
    qst ":authority", ""                          # 0
    qst ":path", "/"                              # 1
    qst "age", "0"                                # 2
    qst "content-disposition", ""                 # 3
    qst "content-length", "0"                     # 4
    qst "cookie", ""                              # 5
    qst "date", ""                                # 6
    qst "etag", ""                                # 7
    qst "if-modified-since", ""                   # 8
    qst "if-none-match", ""                       # 9
    qst "last-modified", ""                       # 10
    qst "link", ""                                # 11
    qst "location", ""                            # 12
    qst "referer", ""                             # 13
    qst "set-cookie", ""                          # 14
    qst ":method", "CONNECT"                      # 15
    qst ":method", "DELETE"                       # 16
    qst ":method", "GET"                          # 17
    qst ":method", "HEAD"                         # 18
    qst ":method", "OPTIONS"                      # 19
    qst ":method", "POST"                         # 20
    qst ":method", "PUT"                          # 21
    qst ":scheme", "http"                         # 22
    qst ":scheme", "https"                        # 23
    qst ":status", "103"                          # 24
    qst ":status", "200"                          # 25
    qst ":status", "304"                          # 26
    qst ":status", "404"                          # 27
    qst ":status", "503"                          # 28
    qst "accept", "*/*"                           # 29
    qst "accept", "application/dns-message"       # 30
    qst "accept-encoding", "gzip, deflate, br"    # 31
    qst "accept-ranges", "bytes"                  # 32
    qst "access-control-allow-headers", "cache-control" # 33
    qst "access-control-allow-headers", "content-type"  # 34
    qst "access-control-allow-origin", "*"        # 35
    qst "cache-control", "max-age=0"              # 36
    qst "cache-control", "max-age=2592000"        # 37
    qst "cache-control", "max-age=604800"         # 38
    qst "cache-control", "no-cache"               # 39
    qst "cache-control", "no-store"               # 40
    qst "cache-control", "public, max-age=31536000" # 41
    qst "content-encoding", "br"                  # 42
    qst "content-encoding", "gzip"                # 43
    qst "content-type", "application/dns-message" # 44
    qst "content-type", "application/javascript"  # 45
    qst "content-type", "application/json"        # 46
    qst "content-type", "application/x-www-form-urlencoded" # 47
    qst "content-type", "image/gif"               # 48
    qst "content-type", "image/jpeg"              # 49
    qst "content-type", "image/png"               # 50
    qst "content-type", "text/css"                # 51
    qst "content-type", "text/html; charset=utf-8" # 52
    qst "content-type", "text/plain"              # 53
    qst "content-type", "text/plain;charset=utf-8" # 54
    qst "range", "bytes=0-"                       # 55
    qst "strict-transport-security", "max-age=31536000" # 56
    qst "strict-transport-security", "max-age=31536000; includesubdomains" # 57
    qst "strict-transport-security", "max-age=31536000; includesubdomains; preload" # 58
    qst "vary", "accept-encoding"                 # 59
    qst "vary", "origin"                          # 60
    qst "x-content-type-options", "nosniff"       # 61
    qst "x-xss-protection", "1; mode=block"       # 62
    qst ":status", "100"                          # 63
    qst ":status", "204"                          # 64
    qst ":status", "206"                          # 65
    qst ":status", "302"                          # 66
    qst ":status", "400"                          # 67
    qst ":status", "403"                          # 68
    qst ":status", "421"                          # 69
    qst ":status", "425"                          # 70
    qst ":status", "500"                          # 71
    qst "accept-language", ""                     # 72
    qst "access-control-allow-credentials", "FALSE" # 73
    qst "access-control-allow-credentials", "TRUE"  # 74
    qst "access-control-allow-headers", "*"       # 75
    qst "access-control-allow-methods", "get"     # 76
    qst "access-control-allow-methods", "get, post, options" # 77
    qst "access-control-allow-methods", "options" # 78
    qst "access-control-expose-headers", "content-length" # 79
    qst "access-control-request-headers", "content-type"  # 80
    qst "access-control-request-method", "get"    # 81
    qst "access-control-request-method", "post"   # 82
    qst "alt-svc", "clear"                        # 83
    qst "authorization", ""                       # 84
    qst "content-security-policy", "script-src 'none'; object-src 'none'; base-uri 'none'" # 85
    qst "early-data", "1"                         # 86
    qst "expect-ct", ""                           # 87
    qst "forwarded", ""                           # 88
    qst "if-range", ""                            # 89
    qst "origin", ""                              # 90
    qst "purpose", "prefetch"                     # 91
    qst "server", ""                              # 92
    qst "timing-allow-origin", "*"                # 93
    qst "upgrade-insecure-requests", "1"          # 94
    qst "user-agent", ""                          # 95
    qst "x-forwarded-for", ""                     # 96
    qst "x-frame-options", "deny"                 # 97
    qst "x-frame-options", "sameorigin"           # 98

.text

# ALPN callback for QUIC ("h3")
h3_alpn_cb:
    sub rsp, 8
    mov r9d, r8d
    mov r8, rcx
    mov rdi, rsi
    mov rsi, rdx
    lea rdx, [rip + h3_alpn_proto]
    mov ecx, h3_alpn_end - h3_alpn_proto
    call SSL_select_next_proto@PLT
    add rsp, 8
    cmp eax, 1
    je 1f
    mov eax, SSL_TLSEXT_ERR_NOACK
    ret
1:  mov eax, SSL_TLSEXT_ERR_OK
    ret

# Decode RFC 9000 §16 QUIC variable-length integer at (rdi=cur, rsi=end)
# -> rax = value, rdx = new_cur (0 on error)
quic_varint_dec:
    cmp rdi, rsi
    jae 8f
    movzx eax, byte ptr [rdi]
    mov ecx, eax
    shr ecx, 6                        # 2-bit length prefix: 0->1B, 1->2B, 2->4B, 3->8B
    and eax, 0x3f
    cmp ecx, 0
    je 1f
    cmp ecx, 1
    je 2f
    cmp ecx, 2
    je 4f
    # 8-byte varint
    lea rdx, [rdi + 8]
    cmp rdx, rsi
    ja 8f
    mov rax, [rdi]
    bswap rax
    mov r8, 0x3fffffffffffffff
    and rax, r8
    ret
4:  lea rdx, [rdi + 4]
    cmp rdx, rsi
    ja 8f
    mov eax, [rdi]
    bswap eax
    and eax, 0x3fffffff
    ret
2:  lea rdx, [rdi + 2]
    cmp rdx, rsi
    ja 8f
    movzx eax, word ptr [rdi]
    xchg al, ah
    and eax, 0x3fff
    ret
1:  lea rdx, [rdi + 1]
    ret
8:  xor edx, edx
    ret

# Encode RFC 9000 §16 QUIC varint (rdi = dst, rsi = val) -> rax = new_dst
quic_varint_enc:
    cmp rsi, 63
    ja 2f
    mov [rdi], sil
    lea rax, [rdi + 1]
    ret
2:  cmp rsi, 16383
    ja 4f
    mov eax, esi
    or eax, 0x4000
    xchg al, ah
    mov [rdi], ax
    lea rax, [rdi + 2]
    ret
4:  mov eax, esi
    or eax, 0x80000000
    bswap eax
    mov [rdi], eax
    lea rax, [rdi + 4]
    ret

# Encode RFC 9204 §4.5.6 QPACK literal field line with literal name (0010 0xxx, 3-bit name len)
# qpack_put_hdr(rdi=dst, rsi=name_p, rdx=name_l, rcx=val_p, r8=val_l) -> rax=new_dst
qpack_put_hdr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rsi                      # name_p
    mov r12, rdx                      # name_l
    mov r13, rcx                      # val_p
    mov r14, r8                       # val_l
    # First byte: 0010 0xxx (N=0, H=0, 3-bit prefix mask 0x07, hi bits 0x20)
    mov esi, 0x07
    mov edx, 0x20
    mov rcx, r12
    call av_hpack_put_int
    mov r15, rax
    xor ecx, ecx
1:  cmp rcx, r12
    jae 2f
    movzx eax, byte ptr [rbx + rcx]
    lea edx, [eax - 'A']
    cmp edx, 25
    ja 11f
    add eax, 32
11: mov [r15 + rcx], al
    inc rcx
    jmp 1b
2:  add r15, r12
    # Value: H=0, 7-bit prefix len
    mov rdi, r15
    mov esi, 0x7f
    xor edx, edx
    mov rcx, r14
    call av_hpack_put_int
    mov rdi, rax
    mov rsi, r13
    mov rcx, r14
    rep movsb
    mov rax, rdi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Inject decoded QPACK header into active HTTP request
qpack_inject_hdr:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    test r12, r12
    jz 9f
    cmp byte ptr [rbx], ':'
    jne .Lqi_reg
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, ":method"
    call av_streq_cstr
    test eax, eax
    jz 1f
    mov rdi, r13
    mov rsi, r14
    call av_http_set_method
    jmp 9f
1:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, ":path"
    call av_streq_cstr
    test eax, eax
    jz 2f
    mov rdi, r13
    mov rsi, r14
    call av_http_set_path
    jmp 9f
2:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, ":authority"
    call av_streq_cstr
    test eax, eax
    jz 9f
    strlit rdi, rsi, "host"
    mov rdx, r13
    mov rcx, r14
    call av_http_add_req_hdr
    jmp 9f
.Lqi_reg:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call av_http_add_req_hdr
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Decode RFC 9204 QPACK header block (rdi = data, rsi = len) -> eax = 0 ok
qpack_decode_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 2064                     # [0..511]=name, [512..2047]=val
    cmp rsi, 2
    jb .Lqd_err
    mov rbx, rdi
    lea r12, [rdi + rsi]
    # 1) Required Insert Count (8-bit prefix int)
    mov dil, [rbx]
    mov sil, 0xff
    lea rdx, [rbx + 1]
    mov rcx, r12
    call av_hpack_int
    test rdx, rdx
    jz .Lqd_err
    mov rbx, rdx
    cmp rbx, r12
    jae .Lqd_err
    # 2) Delta Base (7-bit prefix int)
    mov dil, [rbx]
    mov sil, 0x7f
    lea rdx, [rbx + 1]
    mov rcx, r12
    call av_hpack_int
    test rdx, rdx
    jz .Lqd_err
    mov rbx, rdx
.Lqd_loop:
    cmp rbx, r12
    jae .Lqd_ok
    movzx eax, byte ptr [rbx]
    # A) Indexed Field Line (1Txxxxxx): T=1 -> Static Table (6-bit prefix)
    test al, 0x80
    jz .Lqd_lit_ref
    test al, 0x40
    jz .Lqd_err                       # dynamic table disabled (capacity=0)
    mov dil, al
    mov sil, 0x3f
    lea rdx, [rbx + 1]
    mov rcx, r12
    call av_hpack_int
    test rdx, rdx
    jz .Lqd_err
    mov rbx, rdx
    cmp rax, 98
    ja .Lqd_loop
    shl rax, 4
    lea r13, [rip + qpack_static]
    mov r14, [r13 + rax]
    mov r15, [r13 + rax + 8]
    mov rdi, r14
    call av_strlen
    push rax
    mov rdi, r15
    call av_strlen
    mov rcx, rax
    pop rsi
    mov rdi, r14
    mov rdx, r15
    call qpack_inject_hdr
    jmp .Lqd_loop

.Lqd_lit_ref:
    # B) Literal Field Line with Name Reference (01NTxxxx): T=1 static (4-bit prefix)
    test al, 0x40
    jz .Lqd_lit_lit
    mov dil, al
    mov sil, 0x0f
    lea rdx, [rbx + 1]
    mov rcx, r12
    call av_hpack_int
    test rdx, rdx
    jz .Lqd_err
    mov rbx, rdx
    cmp rax, 98
    ja .Lqd_err
    shl rax, 4
    lea r13, [rip + qpack_static]
    mov r14, [r13 + rax]
    mov rdi, r14
    call av_strlen
    mov r15, rax
    # Read value string (H + 7-bit len)
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 512]
    mov ecx, 1535
    call av_hpack_str
    test rax, rax
    js .Lqd_err
    mov rbx, rdx
    lea rdi, [rsp + 512]
    mov rsi, rax
    call av_dup
    mov rdi, r14
    mov rsi, r15
    mov rcx, rdx
    mov rdx, rax
    call qpack_inject_hdr
    jmp .Lqd_loop

.Lqd_lit_lit:
    # C) Literal Field Line with Literal Name (001NHxxx): H=bit 3, 3-bit name len prefix
    mov r13d, eax                     # save first byte (bit 3 = H)
    mov dil, al
    mov sil, 0x07
    lea rdx, [rbx + 1]
    mov rcx, r12
    call av_hpack_int
    test rdx, rdx
    jz .Lqd_err
    mov r14, rax                      # encoded name len
    lea rax, [rdx + r14]
    cmp rax, r12
    ja .Lqd_err
    mov rbx, rax                      # cursor after name
    test r13d, 0x08                   # H flag?
    jnz 1f
    cmp r14, 511
    ja .Lqd_err
    mov rdi, rdx
    mov rsi, r14
    call av_dup
    mov r14, rax                      # name_p
    mov r15, rdx                      # name_l
    jmp 2f
1:  mov rdi, rdx
    mov rsi, r14
    lea rdx, [rsp]
    mov ecx, 511
    call av_huff_decode
    test rax, rax
    js .Lqd_err
    mov rdi, rsp
    mov rsi, rax
    call av_dup
    mov r14, rax
    mov r15, rdx
2:  # Value string (H + 7-bit len)
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 512]
    mov ecx, 1535
    call av_hpack_str
    test rax, rax
    js .Lqd_err
    mov rbx, rdx
    lea rdi, [rsp + 512]
    mov rsi, rax
    call av_dup
    mov rdi, r14
    mov rsi, r15
    mov rcx, rdx
    mov rdx, rax
    call qpack_inject_hdr
    jmp .Lqd_loop

.Lqd_ok:
    xor eax, eax
    jmp 9f
.Lqd_err:
    mov eax, -1
9:  add rsp, 2064
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Handle one HTTP/3 bidirectional request stream: rdi = SSL* stream
h3_handle_stream:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                       # [0..31]=scratch, [32]=codec, [40..71]=sha256, [72]=body_len, [80]=hdr_end
    mov rbx, rdi                      # stream SSL*
    # Read entire stream until FIN/EOF
    xor r12d, r12d                    # total read
1:  mov rdi, rbx
    lea rsi, [rip + h3_rx_buf]
    add rsi, r12
    mov edx, H3_RX_CAP
    sub edx, r12d
    jle 2f
    cmp edx, 16384
    jbe 11f
    mov edx, 16384
11: call SSL_read@PLT
    test eax, eax
    jle 2f
    movsxd rax, eax
    add r12, rax
    jmp 1b
2:  test r12, r12
    jz .Lh3s_done
    # Reset per-request state
    mov rdi, [rip + h3_arena_mark]
    call av_request_reset
    call av_http_clear_req_hdrs
    mov qword ptr [rip + av_tls_active], 1
    mov qword ptr [rsp + 72], 0       # req_body_len = 0
    # Parse HTTP/3 frames: [frame_type: varint][frame_len: varint][payload]
    lea r13, [rip + h3_rx_buf]        # cur
    lea r14, [r13 + r12]              # end
.Lh3f_loop:
    cmp r13, r14
    jae .Lh3f_dispatch
    mov rdi, r13
    mov rsi, r14
    call quic_varint_dec
    test rdx, rdx
    jz .Lh3s_done
    mov r15, rax                      # frame_type
    mov rdi, rdx
    mov rsi, r14
    call quic_varint_dec
    test rdx, rdx
    jz .Lh3s_done
    mov r13, rdx                      # payload start
    lea rcx, [r13 + rax]              # next frame
    cmp rcx, r14
    ja .Lh3s_done
    push rcx
    push rax
    cmp r15, 1                        # HEADERS
    je .Lh3f_hdrs
    cmp r15, 0                        # DATA
    je .Lh3f_data
    pop rax
    pop r13
    jmp .Lh3f_loop
.Lh3f_hdrs:
    pop rsi                           # len
    mov rdi, r13                      # data
    call qpack_decode_block
    pop r13
    jmp .Lh3f_loop
.Lh3f_data:
    pop rcx                           # len
    mov rax, [rsp + 72 + 8]           # current body_len (+8 for pushed rcx)
    lea rdx, [rax + rcx]
    cmp rdx, H3_RX_CAP
    ja 31f
    lea rdi, [rip + h3_body_buf]
    add rdi, rax
    mov rsi, r13
    mov [rsp + 72 + 8], rdx
    rep movsb
31: pop r13
    jmp .Lh3f_loop

.Lh3f_dispatch:
    lea rdi, [rip + h3_body_buf]
    mov rsi, [rsp + 72]
    call av_http_set_body
    call av_dispatch_request
    # Negotiate compression (zstd / br / gzip)
    lea r14, [rip + av_out_buf]
    mov r15, [rip + av_out_len]
    mov qword ptr [rsp + 32], 0
    call av_resp_status_get
    mov rdi, rax
    call av_resp_ctype_get
    mov rsi, rax
    call av_compress_negotiate
    test eax, eax
    jz 40f
    mov [rsp + 32], rax
    mov edx, eax
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call av_compress_encode
    test rax, rax
    jnz 41f
    mov qword ptr [rsp + 32], 0
    jmp 40f
41: lea r14, [rip + av_gzip_buf]
    mov r15, rax

40: # Encode RFC 9204 QPACK header block into h3_hdr_buf + 16 (leave space for frame hdr)
    lea r12, [rip + h3_hdr_buf + 16]
    mov word ptr [r12], 0x0000        # Required Insert Count = 0, Delta Base = 0
    add r12, 2
    call av_resp_status_get
    cmp rax, 200
    je .Lq200
    cmp rax, 304
    je .Lq304
    cmp rax, 404
    je .Lq404
    mov rdi, rax
    lea rsi, [rsp]
    call av_utoa
    mov r8, rax
    mov rdi, r12
    strlit rsi, rdx, ":status"
    lea rcx, [rsp]
    call qpack_put_hdr
    mov r12, rax
    jmp .Lq_st_done
.Lq200: mov byte ptr [r12], 0xd9      # static index 25 (:status 200) -> 0xc0 | 25
    inc r12
    jmp .Lq_st_done
.Lq304: mov byte ptr [r12], 0xda      # static index 26 (:status 304)
    inc r12
    jmp .Lq_st_done
.Lq404: mov byte ptr [r12], 0xdb      # static index 27 (:status 404)
    inc r12
.Lq_st_done:
    # date, server, security headers, HSTS
    call av_cached_http_date
    mov rcx, rax
    mov r8, rdx
    mov rdi, r12
    strlit rsi, rdx, "date"
    call qpack_put_hdr
    mov r12, rax
    mov rdi, r12
    strlit rsi, rdx, "server"
    strlit rcx, r8, "Asmvel"
    call qpack_put_hdr
    mov r12, rax
    mov byte ptr [r12], 0xfd          # static index 61 (x-content-type-options: nosniff)
    inc r12
    mov rdi, r12
    strlit rsi, rdx, "strict-transport-security"
    strlit rcx, r8, "max-age=63072000; includeSubDomains; preload"
    call qpack_put_hdr
    mov r12, rax
    # content-type, content-encoding, repr-digest, content-length
    call av_resp_status_get
    cmp rax, 204
    je .Lq_extra
    cmp rax, 304
    je .Lq_extra
    cmp rax, 200
    jb .Lq_extra
    call av_resp_ctype_get
    mov r13, rax
    mov rdi, r13
    call av_strlen
    mov r8, rax
    mov rcx, r13
    mov rdi, r12
    strlit rsi, rdx, "content-type"
    call qpack_put_hdr
    mov r12, rax
    mov edi, [rsp + 32]
    test edi, edi
    jz .Lq_rdig
    call av_compress_name
    mov r13, rax
    mov rdi, r13
    call av_strlen
    mov r8, rax
    mov rcx, r13
    mov rdi, r12
    strlit rsi, rdx, "content-encoding"
    call qpack_put_hdr
    mov r12, rax
    mov byte ptr [r12], 0xfb          # static index 59 (vary: accept-encoding)
    inc r12
.Lq_rdig:
    cstr rdi, "Want-Repr-Digest"
    call av_header
    test rax, rax
    jz .Lq_cl
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "sha-256"
    call av_find_ci
    test rax, rax
    js .Lq_cl
    mov rax, [rip + av_sha256@GOTPCREL]
    test rax, rax
    jz .Lq_cl
    mov rcx, [rip + av_b64_encode@GOTPCREL]
    test rcx, rcx
    jz .Lq_cl
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 40]
    call rax
    lea rdi, [rsp + 40]
    mov esi, 32
    xor edx, edx
    call av_b64_encode
    push rdx
    push rax
    call av_sb_reset
    cstr rdi, "sha-256=:"
    call av_sb_cstr
    pop rdi
    pop rsi
    call av_sb_mem
    mov dil, ':'
    call av_sb_char
    call av_sb_finish
    mov rcx, rax
    mov r8, rdx
    mov rdi, r12
    strlit rsi, rdx, "repr-digest"
    call qpack_put_hdr
    mov r12, rax
.Lq_cl:
    mov rdi, r15
    lea rsi, [rsp]
    call av_utoa
    mov r8, rax
    mov rdi, r12
    strlit rsi, rdx, "content-length"
    lea rcx, [rsp]
    call qpack_put_hdr
    mov r12, rax

.Lq_extra:
    # Write HTTP/3 HEADERS frame (type=0x01, len=qpack_len)
    lea rax, [rip + h3_hdr_buf + 16]
    mov rsi, r12
    sub rsi, rax                      # qpack_len
    mov [rsp + 80], rsi               # save qpack_len (keeps rsp 16-byte aligned!)
    lea rdi, [rsp]
    mov byte ptr [rdi], 0x01          # H3 FRAME_HEADERS
    inc rdi
    call quic_varint_enc
    lea rsi, [rsp]
    mov rdx, rax
    sub rdx, rsi
    mov rdi, rbx
    call av_tls_write_all
    mov rdx, [rsp + 80]               # qpack_len
    mov rdi, rbx
    lea rsi, [rip + h3_hdr_buf + 16]
    call av_tls_write_all
    # Write HTTP/3 DATA frame (type=0x00, len=r15) if body non-empty
    cmp qword ptr [rip + av_head_request], 0
    jne .Lh3s_fin
    call av_resp_status_get
    cmp rax, 204
    je .Lh3s_fin
    cmp rax, 304
    je .Lh3s_fin
    cmp rax, 200
    jb .Lh3s_fin
    test r15, r15
    jz .Lh3s_fin
    lea rdi, [rsp]
    mov byte ptr [rdi], 0x00          # H3 FRAME_DATA
    inc rdi
    mov rsi, r15
    call quic_varint_enc
    lea rsi, [rsp]
    mov rdx, rax
    sub rdx, rsi
    mov rdi, rbx
    call av_tls_write_all
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call av_tls_write_all
.Lh3s_fin:
    mov rdi, rbx
    xor esi, esi
    call SSL_stream_conclude@PLT
.Lh3s_done:
    mov qword ptr [rip + av_tls_active], 0
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Run HTTP/3 QUIC listener loop on (rdi = host_cstr, rsi = port)
h3_run_server:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov r14, rdi                      # host
    mov r15, rsi                      # port
    call av_db_forget
    call av_arena_mark
    mov [rip + h3_arena_mark], rax
    # Resolve cert & key
    cstr rdi, "TLS_CERT"
    lea rsi, [rip + h3_def_cert]
    call av_env_or
    mov r12, rax
    cstr rdi, "TLS_KEY"
    lea rsi, [rip + h3_def_key]
    call av_env_or
    mov r13, rax
    # Create OpenSSL 3.5 QUIC server SSL_CTX
    call OSSL_QUIC_server_method@PLT
    mov rdi, rax
    call SSL_CTX_new@PLT
    test rax, rax
    jz .Lh3_fail
    mov rbx, rax                      # ctx
    mov rdi, rbx
    mov esi, SSL_CTRL_SET_GROUPS_LIST
    xor edx, edx
    lea rcx, [rip + h3_pq_groups]
    call SSL_CTX_ctrl@PLT
    mov rdi, rbx
    lea rsi, [rip + h3_alpn_cb]
    xor edx, edx
    call SSL_CTX_set_alpn_select_cb@PLT
    mov rdi, rbx
    mov rsi, r12
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_certificate_file@PLT
    cmp eax, 1
    jne .Lh3_fail
    mov rdi, rbx
    mov rsi, r13
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_PrivateKey_file@PLT
    cmp eax, 1
    jne .Lh3_fail
    # Create UDP socket (AF_INET=2, SOCK_DGRAM=2 | SOCK_CLOEXEC)
    mov r12, -1
    mov eax, SYS_socket
    mov edi, 2
    mov esi, 2 | 0x80000
    xor edx, edx
    syscall
    test rax, rax
    js .Lh3_fail
    mov r12, rax                      # udp_fd
    mov eax, SYS_setsockopt
    mov rdi, r12
    mov esi, 1
    mov edx, 2                        # SO_REUSEADDR
    lea r10, [rip + h3_one]
    mov r8d, 4
    syscall
    mov edi, 2
    mov rsi, r14
    lea rdx, [rsp + 4]
    call inet_pton@PLT
    cmp eax, 1
    jne .Lh3_fail
    mov word ptr [rsp], 2
    mov eax, r15d
    xchg al, ah
    mov [rsp + 2], ax
    mov qword ptr [rsp + 8], 0
    mov eax, SYS_bind
    mov rdi, r12
    mov rsi, rsp
    mov edx, 16
    syscall
    test rax, rax
    js .Lh3_fail
    # Wrap UDP socket in OpenSSL 3.5 QUIC listener
    mov rdi, rbx
    xor esi, esi
    call SSL_new_listener@PLT
    test rax, rax
    jz .Lh3_fail
    mov r13, rax                      # listener SSL*
    mov rdi, r13
    mov esi, r12d
    call SSL_set_fd@PLT
    mov rdi, r13
    call SSL_listen@PLT
    cmp eax, 1
    jne .Lh3_fail

    # Main QUIC accept loop
.Lh3_accept:
    mov rdi, r13
    xor esi, esi
    call SSL_accept_connection@PLT
    test rax, rax
    jz .Lh3_accept
    mov r14, rax                      # QUIC conn SSL*
    mov rdi, r14
    mov esi, SSL_INCOMING_STREAM_ACCEPT
    xor edx, edx
    call SSL_set_incoming_stream_policy@PLT
    # Send server HTTP/3 unidirectional Control Stream + SETTINGS
    mov rdi, r14
    mov esi, SSL_STREAM_FLAG_UNI
    call SSL_new_stream@PLT
    test rax, rax
    jz .Lh3_strms
    mov r15, rax                      # ctrl stream (keep alive for conn lifetime)
    mov rdi, r15
    lea rsi, [rip + h3_ctrl_init]
    mov edx, h3_ctrl_init_end - h3_ctrl_init
    call av_tls_write_all
    jmp .Lh3_strms_go
.Lh3_strms:
    xor r15d, r15d
.Lh3_strms_go:
    # Accept incoming streams (0 = blocking any type); skip client uni control/QPACK streams
    mov rdi, r14
    xor esi, esi
    call SSL_accept_stream@PLT
    test rax, rax
    jz .Lh3_conn_close
    mov [rsp + 32], rax               # keep rsp 16-byte aligned!
    mov rdi, rax
    call SSL_get_stream_type@PLT
    cmp eax, SSL_STREAM_TYPE_BIDI
    jne .Lh3_skip_uni
    mov rdi, [rsp + 32]
    call h3_handle_stream
.Lh3_skip_uni:
    mov rdi, [rsp + 32]
    call SSL_free@PLT
    jmp .Lh3_strms_go
.Lh3_conn_close:
    test r15, r15
    jz 1f
    mov rdi, r15
    call SSL_free@PLT
1:  mov rdi, r14
    call SSL_shutdown@PLT
    mov rdi, r14
    call SSL_free@PLT
    jmp .Lh3_accept
.Lh3_fail:
    cmp r12, 0
    jl 90f
    mov eax, SYS_close
    mov rdi, r12
    syscall
90: mov eax, 1
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Called by serve:tls to co-host HTTP/3 over UDP on the same TLS_PORT (sets av_h3_port for Alt-Svc)
.globl av_h3_start_background
av_h3_start_background:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov [rip + av_h3_port], rsi
    mov eax, SYS_fork
    syscall
    test rax, rax
    jnz 9f
    # Child: exit automatically if parent dies
    mov eax, 157                      # PR_SET_PDEATHSIG
    mov edi, 1
    mov esi, 15
    syscall
    mov rdi, rbx
    mov rsi, r12
    call h3_run_server
    mov eax, SYS_exit_group
    xor edi, edi
    syscall
9:  add rsp, 8
    pop r12
    pop rbx
    ret

command "serve:h3", av_serve_h3, "Serve HTTP/3 over QUIC natively via OpenSSL 3.5 (TLS_HOST, TLS_PORT)"
.globl av_serve_h3
av_serve_h3:
    push rbx
    push r12
    sub rsp, 8
    cstr rdi, "TLS_HOST"
    call av_env
    test rdx, rdx
    jnz 1f
    cstr rdi, "APP_HOST"
    cstr rsi, "127.0.0.1"
    call av_env_or
1:  mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rbx, rax
    cstr rdi, "TLS_PORT"
    mov esi, 8443
    call av_env_int
    mov r12, rax
    mov [rip + av_h3_port], rax
    call av_sb_reset
    cstr rdi, "\n   INFO  Asmvel native HTTP/3 (QUIC) server running on [https://"
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    mov dil, ':'
    call av_sb_char
    mov rdi, r12
    call av_sb_int
    cstr rdi, "] (OpenSSL 3.5 QUIC + QPACK, zero Go).\n\n"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
    mov rdi, rbx
    mov rsi, r12
    call h3_run_server
    add rsp, 8
    pop r12
    pop rbx
    ret
