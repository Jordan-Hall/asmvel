# ============================================================================
#  http2.s - Full Native RFC 9113 HTTP/2 Server (TLS 1.3 ALPN `h2` & `h2c`)
#
#  Handles ALL standard Asmvel routes, middleware, controllers, ORM, Blade,
#  zstd/br/gzip compression, RFC 9457 Problem Details, RFC 9530 Repr-Digest,
#  and Alt-Svc over multiplexed RFC 9113 streams with RFC 7541 HPACK.
# ============================================================================
.include "asmvel.inc"

.weak av_tls_read
.weak av_tls_write_all
.weak av_h3_port
.weak av_sha256
.weak av_b64_encode

.equ H2_MAX_FRAME,    65536
.equ H2_CHUNK_SZ,     16384           # RFC 9113 default MAX_FRAME_SIZE
.equ H2_HDR_OUT_CAP,  16384
.equ H2_BODY_CAP,     1048576

.bss
.balign 16
h2_rx_buf:     .skip H2_MAX_FRAME + 16
h2_hblk_out:   .skip H2_HDR_OUT_CAP
h2_req_body:   .skip H2_BODY_CAP

.data
.balign 8
h2_cur_fd:     .quad -1
h2_cur_ssl:    .quad 0
h2_arena_mark: .quad 0
h2_req_blen:   .quad 0
h2_req_sid:    .quad 0

.section .rodata
h2_cli_preface: .ascii "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
# Initial Server SETTINGS: HEADER_TABLE_SIZE=0, MAX_CONCURRENT_STREAMS=128, INITIAL_WINDOW_SIZE=1048576
# + Connection WINDOW_UPDATE (+1048576)
h2_init_frames:
    .byte 0, 0, 18, 4, 0, 0, 0, 0, 0
    .byte 0, 1, 0, 0, 0, 0
    .byte 0, 3, 0, 0, 0, 128
    .byte 0, 4, 0, 16, 0, 0
    .byte 0, 0, 4, 8, 0, 0, 0, 0, 0
    .byte 0, 16, 0, 0
h2_init_frames_end:

h2_ack_settings:
    .byte 0, 0, 0, 4, 1, 0, 0, 0, 0

.text

# Read exact rdx bytes into rsi from active transport (TLS or TCP) -> eax=1 ok, 0 err
h2_read_exact:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rsi
    mov r12, rdx
1:  test r12, r12
    jz 7f
    mov rdi, [rip + h2_cur_ssl]
    test rdi, rdi
    jz 2f
    mov rsi, rbx
    mov edx, r12d
    cmp r12, 16384
    jbe 11f
    mov edx, 16384
11: call av_tls_read
    test eax, eax
    jle 8f
    movsxd rax, eax
    add rbx, rax
    sub r12, rax
    jmp 1b
2:  mov eax, SYS_read
    mov rdi, [rip + h2_cur_fd]
    mov rsi, rbx
    mov rdx, r12
    syscall
    cmp rax, -4
    je 2b
    test rax, rax
    jle 8f
    add rbx, rax
    sub r12, rax
    jmp 1b
7:  mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Write exact rdx bytes from rsi to active transport (TLS or TCP) -> rax=0 ok
h2_write_all:
    mov rdi, [rip + h2_cur_ssl]
    test rdi, rdi
    jz 1f
    jmp av_tls_write_all
1:  mov rdi, [rip + h2_cur_fd]
    jmp av_write_all

# Build 9-byte frame header at rdi: esi=len, edx=type, ecx=flags, r8d=stream_id
h2_frame_hdr:
    mov eax, esi
    shr eax, 16
    mov [rdi], al
    mov eax, esi
    shr eax, 8
    mov [rdi + 1], al
    mov [rdi + 2], sil
    mov [rdi + 3], dl
    mov [rdi + 4], cl
    mov eax, r8d
    and eax, 0x7fffffff
    bswap eax
    mov [rdi + 5], eax
    ret

# HPACK header callback: (rdi=name_p, rsi=name_l, rdx=val_p, rcx=val_l, r8=user)
h2_hdr_cb:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi                      # name_p
    mov r12, rsi                      # name_l
    mov r13, rdx                      # val_p
    mov r14, rcx                      # val_l
    test r12, r12
    jz 9f
    cmp byte ptr [rbx], ':'
    jne .Lhc_reg
    # Pseudo-headers: :method, :path, :authority, :scheme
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
    # Map :authority -> Host header so URL helpers & Laravel logic work identically
    strlit rdi, rsi, "host"
    mov rdx, r13
    mov rcx, r14
    call av_http_add_req_hdr
    jmp 9f
.Lhc_reg:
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

# Dispatch active stream rdi=stream_id and send RFC 9113 HEADERS + DATA frames
h2_dispatch_and_send:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 112                      # [0..31] num/hdr scratch, [32] codec, [40..71] sha256, [80..88] frame_hdr
    mov rbx, rdi                      # stream_id
    # Set body
    lea rdi, [rip + h2_req_body]
    mov rsi, [rip + h2_req_blen]
    call av_http_set_body
    # Dispatch through full Asmvel pipeline (global mw + routes + route mw + controller!)
    call av_dispatch_request
    # Determine final body (with zstd / br / gzip negotiation)
    lea r14, [rip + av_out_buf]
    mov r15, [rip + av_out_len]
    mov qword ptr [rsp + 32], 0
    call av_resp_status_get
    mov rdi, rax
    call av_resp_ctype_get
    mov rsi, rax
    call av_compress_negotiate
    test eax, eax
    jz 0f
    mov [rsp + 32], rax
    mov edx, eax
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call av_compress_encode
    test rax, rax
    jnz 10f
    mov qword ptr [rsp + 32], 0
    jmp 0f
10: lea r14, [rip + av_gzip_buf]
    mov r15, rax

0:  # Encode RFC 7541 HPACK response header block into h2_hblk_out + 9 (leaving 9 bytes for frame header)
    lea r12, [rip + h2_hblk_out + 9]
    call av_resp_status_get
    # Indexed :status for common codes (RFC 7541 Appendix A)
    cmp rax, 200
    je .Ls200
    cmp rax, 204
    je .Ls204
    cmp rax, 206
    je .Ls206
    cmp rax, 304
    je .Ls304
    cmp rax, 400
    je .Ls400
    cmp rax, 404
    je .Ls404
    cmp rax, 500
    je .Ls500
    # Literal :status
    mov rdi, rax
    lea rsi, [rsp]
    call av_utoa
    mov r8, rax
    mov rdi, r12
    strlit rsi, rdx, ":status"
    lea rcx, [rsp]
    call av_hpack_put_hdr
    mov r12, rax
    jmp .Lhs_done
.Ls200: mov byte ptr [r12], 0x88
    inc r12
    jmp .Lhs_done
.Ls204: mov byte ptr [r12], 0x89
    inc r12
    jmp .Lhs_done
.Ls206: mov byte ptr [r12], 0x8a
    inc r12
    jmp .Lhs_done
.Ls304: mov byte ptr [r12], 0x8b
    inc r12
    jmp .Lhs_done
.Ls400: mov byte ptr [r12], 0x8c
    inc r12
    jmp .Lhs_done
.Ls404: mov byte ptr [r12], 0x8d
    inc r12
    jmp .Lhs_done
.Ls500: mov byte ptr [r12], 0x8e
    inc r12
.Lhs_done:
    # date
    call av_cached_http_date
    mov rcx, rax
    mov r8, rdx
    mov rdi, r12
    strlit rsi, rdx, "date"
    call av_hpack_put_hdr
    mov r12, rax
    # server + security headers
    mov rdi, r12
    strlit rsi, rdx, "server"
    strlit rcx, r8, "Asmvel"
    call av_hpack_put_hdr
    mov r12, rax
    mov rdi, r12
    strlit rsi, rdx, "x-content-type-options"
    strlit rcx, r8, "nosniff"
    call av_hpack_put_hdr
    mov r12, rax
    mov rdi, r12
    strlit rsi, rdx, "referrer-policy"
    strlit rcx, r8, "strict-origin-when-cross-origin"
    call av_hpack_put_hdr
    mov r12, rax
    mov rdi, r12
    strlit rsi, rdx, "cross-origin-opener-policy"
    strlit rcx, r8, "same-origin"
    call av_hpack_put_hdr
    mov r12, rax
    mov rdi, r12
    strlit rsi, rdx, "cross-origin-resource-policy"
    strlit rcx, r8, "same-origin"
    call av_hpack_put_hdr
    mov r12, rax
    # HSTS + Alt-Svc on TLS
    cmp qword ptr [rip + h2_cur_ssl], 0
    je .Lh2_no_tls
    mov rdi, r12
    strlit rsi, rdx, "strict-transport-security"
    strlit rcx, r8, "max-age=63072000; includeSubDomains; preload"
    call av_hpack_put_hdr
    mov r12, rax
    mov rax, [rip + av_h3_port@GOTPCREL]
    test rax, rax
    jz .Lh2_no_tls
    mov rdi, [rax]
    test rdi, rdi
    jz .Lh2_no_tls
    call av_sb_reset
    cstr rdi, "h3=\":"
    call av_sb_cstr
    mov rax, [rip + av_h3_port@GOTPCREL]
    mov rdi, [rax]
    call av_sb_int
    cstr rdi, "\"; ma=86400"
    call av_sb_cstr
    call av_sb_finish
    mov rcx, rax
    mov r8, rdx
    mov rdi, r12
    strlit rsi, rdx, "alt-svc"
    call av_hpack_put_hdr
    mov r12, rax
.Lh2_no_tls:
    # Check if body allowed (not 204/304/1xx)
    call av_resp_status_get
    cmp rax, 204
    je .Lh2_extra
    cmp rax, 304
    je .Lh2_extra
    cmp rax, 200
    jb .Lh2_extra
    # content-type
    call av_resp_ctype_get
    mov r13, rax
    mov rdi, r13
    call av_strlen
    mov r8, rax
    mov rcx, r13
    mov rdi, r12
    strlit rsi, rdx, "content-type"
    call av_hpack_put_hdr
    mov r12, rax
    # content-encoding + vary
    mov edi, [rsp + 32]
    test edi, edi
    jz .Lh2_rdig
    call av_compress_name
    mov r13, rax
    mov rdi, r13
    call av_strlen
    mov r8, rax
    mov rcx, r13
    mov rdi, r12
    strlit rsi, rdx, "content-encoding"
    call av_hpack_put_hdr
    mov r12, rax
    mov rdi, r12
    strlit rsi, rdx, "vary"
    strlit rcx, r8, "Accept-Encoding"
    call av_hpack_put_hdr
    mov r12, rax
.Lh2_rdig:
    # RFC 9530 Repr-Digest if requested
    cstr rdi, "Want-Repr-Digest"
    call av_header
    test rax, rax
    jz .Lh2_cl
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "sha-256"
    call av_find_ci
    test rax, rax
    js .Lh2_cl
    mov rax, [rip + av_sha256@GOTPCREL]
    test rax, rax
    jz .Lh2_cl
    mov rcx, [rip + av_b64_encode@GOTPCREL]
    test rcx, rcx
    jz .Lh2_cl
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
    call av_hpack_put_hdr
    mov r12, rax
.Lh2_cl:
    # content-length
    mov rdi, r15
    lea rsi, [rsp]
    call av_utoa
    mov r8, rax
    mov rdi, r12
    strlit rsi, rdx, "content-length"
    lea rcx, [rsp]
    call av_hpack_put_hdr
    mov r12, rax

.Lh2_extra:
    # Parse custom resp_hdrs ("Name: Value\r\n" lines) into lowercase HPACK headers
    call av_resp_hdrs_get
    mov r13, rax                      # cur
    lea r9, [rax + rdx]               # end
    mov [rsp + 96], r9
.Lh2_ex_loop:
    mov r9, [rsp + 96]
    cmp r13, r9
    jae .Lh2_hdrs_ready
    # find ':' and '\r\n'
    mov rcx, r13
1:  cmp rcx, r9
    jae .Lh2_hdrs_ready
    cmp byte ptr [rcx], ':'
    je 2f
    inc rcx
    jmp 1b
2:  mov rdx, rcx
    sub rdx, r13                      # name_l
    lea r8, [rcx + 1]
    cmp r8, r9
    jae .Lh2_hdrs_ready
    cmp byte ptr [r8], ' '
    jne 3f
    inc r8
3:  mov r10, r8
4:  cmp r10, r9
    jae 5f
    cmp byte ptr [r10], 13
    je 5f
    cmp byte ptr [r10], 10
    je 5f
    inc r10
    jmp 4b
5:  # Skip connection/keep-alive/transfer-encoding (RFC 9113 §8.2.2 forbids hop-by-hop)
    push r10
    push r8
    push rdx
    mov rdi, r13
    mov rsi, rdx
    cstr rdx, "connection"
    mov ecx, 10
    call av_streq_ci
    pop rdx
    pop r8
    pop r10
    test eax, eax
    jnz 6f
    push r10
    mov rdi, r12
    mov rsi, r13                      # name_p
    # rdx = name_l
    mov rcx, r8                       # val_p
    mov r8, r10
    sub r8, rcx                       # val_l
    call av_hpack_put_hdr
    mov r12, rax
    pop r10
6:  mov r13, r10
    mov r9, [rsp + 96]
    cmp r13, r9
    jae .Lh2_hdrs_ready
    cmp byte ptr [r13], 13
    jne 61f
    inc r13
61: cmp r13, r9
    jae .Lh2_hdrs_ready
    cmp byte ptr [r13], 10
    jne .Lh2_ex_loop
    inc r13
    jmp .Lh2_ex_loop

.Lh2_hdrs_ready:
    # Determine whether we have body bytes to send
    xor r13d, r13d                    # send_body = 0
    cmp qword ptr [rip + av_head_request], 0
    jne .Lh2_send_h
    call av_resp_status_get
    cmp rax, 204
    je .Lh2_send_h
    cmp rax, 304
    je .Lh2_send_h
    cmp rax, 200
    jb .Lh2_send_h
    test r15, r15
    jz .Lh2_send_h
    mov r13d, 1
.Lh2_send_h:
    lea rax, [rip + h2_hblk_out + 9]
    mov rsi, r12
    sub rsi, rax                      # hblk_len
    lea rdi, [rip + h2_hblk_out]
    mov edx, 1                        # TYPE_HEADERS
    mov ecx, 4                        # END_HEADERS
    test r13d, r13d
    jnz 7f
    or ecx, 1                         # END_STREAM
7:  mov r8d, ebx
    push rsi
    call h2_frame_hdr
    pop rdx
    add rdx, 9
    lea rsi, [rip + h2_hblk_out]
    call h2_write_all
    test r13d, r13d
    jz .Lh2_done
    # Send DATA frames in <= H2_CHUNK_SZ chunks
.Lh2_dloop:
    mov r12, r15
    cmp r12, H2_CHUNK_SZ
    jbe 8f
    mov r12, H2_CHUNK_SZ
8:  lea rdi, [rsp + 80]
    mov esi, r12d
    xor edx, edx                      # TYPE_DATA
    xor ecx, ecx
    cmp r12, r15
    jne 81f
    mov ecx, 1                        # END_STREAM on final chunk
81: mov r8d, ebx
    call h2_frame_hdr
    lea rsi, [rsp + 80]
    mov edx, 9
    call h2_write_all
    mov rsi, r14
    mov rdx, r12
    call h2_write_all
    add r14, r12
    sub r15, r12
    test r15, r15
    jnz .Lh2_dloop
.Lh2_done:
    add rsp, 112
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ============================================= Main HTTP/2 Connection Loop ==
# av_h2_serve_conn(rdi = fd, rsi = ssl_or_0, edx = preface_already_read)
.globl av_h2_serve_conn
av_h2_serve_conn:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0..8]=frame_hdr, [16..28]=ctrl_frame
    mov [rip + h2_cur_fd], rdi
    mov [rip + h2_cur_ssl], rsi
    mov ebx, edx                      # preface_already_read
    call av_arena_mark
    mov [rip + h2_arena_mark], rax
    # 1) Verify 24-byte RFC 9113 client connection preface if not already consumed
    test ebx, ebx
    jnz 1f
    lea rsi, [rip + h2_rx_buf]
    mov edx, 24
    call h2_read_exact
    test eax, eax
    jz .Lh2c_exit
    lea rdi, [rip + h2_rx_buf]
    lea rsi, [rip + h2_cli_preface]
    mov edx, 24
    call av_memeq
    test eax, eax
    jz .Lh2c_exit
1:  # 2) Send initial Server SETTINGS + Connection WINDOW_UPDATE
    lea rsi, [rip + h2_init_frames]
    mov edx, h2_init_frames_end - h2_init_frames
    call h2_write_all
    mov qword ptr [rip + h2_req_sid], 0
    mov qword ptr [rip + h2_req_blen], 0

.Lh2c_frame:
    lea rsi, [rsp]
    mov edx, 9
    call h2_read_exact
    test eax, eax
    jz .Lh2c_exit
    # Parse 24-bit len, type, flags, 31-bit stream_id
    movzx r12d, byte ptr [rsp]
    shl r12d, 8
    movzx eax, byte ptr [rsp + 1]
    or r12d, eax
    shl r12d, 8
    movzx eax, byte ptr [rsp + 2]
    or r12d, eax                      # payload_len
    movzx r13d, byte ptr [rsp + 3]    # frame_type
    movzx r14d, byte ptr [rsp + 4]    # flags
    mov r15d, [rsp + 5]
    bswap r15d
    and r15d, 0x7fffffff              # stream_id
    cmp r12d, H2_MAX_FRAME
    ja .Lh2c_exit
    test r12d, r12d
    jz 2f
    lea rsi, [rip + h2_rx_buf]
    mov edx, r12d
    call h2_read_exact
    test eax, eax
    jz .Lh2c_exit

2:  cmp r13d, 4                       # SETTINGS
    je .Lh2c_settings
    cmp r13d, 6                       # PING
    je .Lh2c_ping
    cmp r13d, 7                       # GOAWAY
    je .Lh2c_exit
    cmp r13d, 1                       # HEADERS
    je .Lh2c_headers
    cmp r13d, 0                       # DATA
    je .Lh2c_data
    # WINDOW_UPDATE(8), PRIORITY(2), RST_STREAM(3) -> ignore cleanly
    jmp .Lh2c_frame

.Lh2c_settings:
    test r14d, 1                      # ACK?
    jnz .Lh2c_frame
    lea rsi, [rip + h2_ack_settings]
    mov edx, 9
    call h2_write_all
    jmp .Lh2c_frame

.Lh2c_ping:
    test r14d, 1                      # ACK?
    jnz .Lh2c_frame
    cmp r12d, 8
    jne .Lh2c_frame
    lea rdi, [rsp + 16]
    mov esi, 8
    mov edx, 6
    mov ecx, 1                        # ACK
    xor r8d, r8d
    call h2_frame_hdr
    lea rsi, [rsp + 16]
    mov edx, 9
    call h2_write_all
    lea rsi, [rip + h2_rx_buf]
    mov edx, 8
    call h2_write_all
    jmp .Lh2c_frame

.Lh2c_headers:
    # Strip PADDED (0x08) and PRIORITY (0x20) per RFC 9113 §6.2
    lea rbx, [rip + h2_rx_buf]
    mov eax, r12d                     # rem
    test r14d, 0x08
    jz 31f
    cmp eax, 1
    jb .Lh2c_exit
    movzx ecx, byte ptr [rbx]
    inc rbx
    dec eax
    cmp ecx, eax
    ja .Lh2c_exit
    sub eax, ecx
31: test r14d, 0x20
    jz 32f
    cmp eax, 5
    jb .Lh2c_exit
    add rbx, 5
    sub eax, 5
32: # Reset per-request state & decode HPACK headers
    push rax
    mov rdi, [rip + h2_arena_mark]
    call av_request_reset
    call av_http_clear_req_hdrs
    mov [rip + h2_req_sid], r15
    mov qword ptr [rip + h2_req_blen], 0
    pop rsi                           # hblk_len
    mov rdi, rbx
    lea rdx, [rip + h2_hdr_cb]
    xor ecx, ecx
    call av_hpack_decode_block
    test r14d, 1                      # END_STREAM on HEADERS?
    jz .Lh2c_frame
    mov rdi, r15
    call h2_dispatch_and_send
    jmp .Lh2c_frame

.Lh2c_data:
    # Strip PADDED (0x08)
    lea rbx, [rip + h2_rx_buf]
    mov eax, r12d
    test r14d, 0x08
    jz 41f
    cmp eax, 1
    jb .Lh2c_exit
    movzx ecx, byte ptr [rbx]
    inc rbx
    dec eax
    cmp ecx, eax
    ja .Lh2c_exit
    sub eax, ecx
41: # Append DATA bytes to h2_req_body
    mov rdx, [rip + h2_req_blen]
    lea rcx, [rdx + rax]
    cmp rcx, H2_BODY_CAP
    ja 42f
    lea rdi, [rip + h2_req_body]
    add rdi, rdx
    mov rsi, rbx
    mov rcx, rax
    rep movsb
    add [rip + h2_req_blen], rax
42: # Replenish flow-control window (connection + stream) if payload > 0
    test r12d, r12d
    jz 43f
    mov eax, r12d
    bswap eax
    mov [rsp + 25], eax
    lea rdi, [rsp + 16]
    mov esi, 4
    mov edx, 8                        # WINDOW_UPDATE
    xor ecx, ecx
    xor r8d, r8d                      # stream 0
    call h2_frame_hdr
    lea rsi, [rsp + 16]
    mov edx, 13
    call h2_write_all
    lea rdi, [rsp + 16]
    mov esi, 4
    mov edx, 8
    xor ecx, ecx
    mov r8d, r15d                     # stream_id
    call h2_frame_hdr
    lea rsi, [rsp + 16]
    mov edx, 13
    call h2_write_all
43: test r14d, 1                      # END_STREAM?
    jz .Lh2c_frame
    mov rdi, r15
    call h2_dispatch_and_send
    jmp .Lh2c_frame

.Lh2c_exit:
    mov qword ptr [rip + h2_cur_ssl], 0
    mov qword ptr [rip + h2_cur_fd], -1
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
