# ============================================================================
#  grpc.s - Pure x86-64 assembly RFC 9113 HTTP/2 (h2c) + gRPC server
#           Compatible with k6/net/grpc, grpcurl -plaintext, grpc-go, tonic
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_grpc_methods
.weak __stop_asmvel_grpc_methods

.equ MAX_GRPC_WORKERS, 128
.equ MAX_STREAMS,      64
.equ STRM_PATH_CAP,    256
.equ STRM_DATA_CAP,    65536
.equ STRM_SLOT_SZ,     16 + STRM_PATH_CAP + STRM_DATA_CAP   # id(8), plen(4), dlen(4), path[256], data[65536]
.equ RESP_PB_CAP,      262144

.data
.balign 8
grpc_listen_fd: .quad -1
grpc_nworkers:  .quad 4
grpc_stopping:  .quad 0
grpc_arena_base: .quad 0
grpc_one:       .long 1
grpc_tv:        .quad 30, 0

.bss
.balign 16
grpc_wpids:     .skip MAX_GRPC_WORKERS * 8
h2_dyn_tab:     .skip 8 + 32 * 256
h2_streams:     .skip MAX_STREAMS * STRM_SLOT_SZ
h2_frame_buf:   .skip 131072
grpc_resp_pb:   .skip RESP_PB_CAP
grpc_wire_out:  .skip RESP_PB_CAP + 256

.section .rodata
h2_preface:     .ascii "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
# Server initial SETTINGS: HEADER_TABLE_SIZE(1)=0, MAX_CONCURRENT_STREAMS(3)=128, INITIAL_WINDOW_SIZE(4)=1048576
# + Connection WINDOW_UPDATE (+1048576)
h2_srv_init:
    # Frame 1: SETTINGS (len=18, type=4, flags=0, stream=0)
    .byte 0, 0, 18, 4, 0, 0, 0, 0, 0
    .byte 0, 1, 0, 0, 0, 0            # HEADER_TABLE_SIZE = 0 (RFC 7541: no dynamic eviction drift)
    .byte 0, 3, 0, 0, 0, 128          # MAX_CONCURRENT_STREAMS = 128
    .byte 0, 4, 0, 16, 0, 0           # INITIAL_WINDOW_SIZE = 1048576
    # Frame 2: WINDOW_UPDATE (len=4, type=8, flags=0, stream=0) +1048576
    .byte 0, 0, 4, 8, 0, 0, 0, 0, 0
    .byte 0, 16, 0, 0
h2_srv_init_end:

h2_settings_ack:
    .byte 0, 0, 0, 4, 1, 0, 0, 0, 0

# Response HEADERS payload: :status 200 (0x88) + content-type: application/grpc
h2_resp_hdrs:
    .byte 0x88
    .byte 0x0f, 0x10, 16
    .ascii "application/grpc"
h2_resp_hdrs_end:

# Trailer prefix: literal name "grpc-status" (len 11)
h2_trailer_pfx:
    .byte 0x00, 11
    .ascii "grpc-status"
h2_trailer_pfx_end:

.text

grpc_stop_handler:
    mov qword ptr [rip + grpc_stopping], 1
    xor ecx, ecx
1:  cmp rcx, [rip + grpc_nworkers]
    jae 9f
    lea rdx, [rip + grpc_wpids]
    mov rdi, [rdx + rcx*8]
    test rdi, rdi
    jle 2f
    push rcx
    mov eax, SYS_kill
    mov esi, 15
    syscall
    pop rcx
2:  inc rcx
    jmp 1b
9:  ret

grpc_set_sig:
    sub rsp, 40
    mov [rsp], rsi
    mov qword ptr [rsp + 8], 0x04000000
    lea rax, [rip + grpc_sig_restorer]
    mov [rsp + 16], rax
    mov qword ptr [rsp + 24], 0
    mov eax, SYS_rt_sigaction
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    syscall
    add rsp, 40
    ret
grpc_sig_restorer:
    mov eax, 15
    syscall

# read_exact(rdi = fd, rsi = buf, rdx = len) -> eax = 1 ok, 0 eof/err
h2_read_exact:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
1:  test r13, r13
    jz 7f
    mov eax, SYS_read
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    syscall
    cmp rax, -4                       # EINTR
    je 1b
    test rax, rax
    jle 8f
    add r12, rax
    sub r13, rax
    jmp 1b
7:  mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  pop r13
    pop r12
    pop rbx
    ret

# Find or allocate stream slot for stream_id rdi -> rax = slot ptr or 0
h2_get_stream:
    lea rax, [rip + h2_streams]
    xor ecx, ecx
    xor r8d, r8d                      # first free slot
1:  cmp ecx, MAX_STREAMS
    jae 2f
    cmp [rax], rdi
    je 9f
    cmp qword ptr [rax], 0
    jne 11f
    test r8, r8
    jnz 11f
    mov r8, rax
11: add rax, STRM_SLOT_SZ
    inc ecx
    jmp 1b
2:  test r8, r8
    jz 8f
    mov [r8], rdi
    mov dword ptr [r8 + 8], 0
    mov dword ptr [r8 + 12], 0
    mov rax, r8
    ret
8:  xor eax, eax
9:  ret

# Write 9-byte HTTP/2 frame header at rdi: esi=len, edx=type, ecx=flags, r8d=stream_id
h2_put_hdr:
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
    bswap eax
    mov [rdi + 5], eax
    ret

# Dispatch completed gRPC stream: rdi = fd, rsi = slot ptr
h2_dispatch_grpc:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0]=fd, [8]=slot, [16]=stream_id, [24]=grpc_status
    mov [rsp], rdi
    mov [rsp + 8], rsi
    mov rax, [rsi]
    mov [rsp + 16], rax
    mov qword ptr [rsp + 24], 0       # status OK
    # Reset arena per RPC call to saved mark
    mov rdi, [rip + grpc_arena_base]
    call av_arena_reset
    mov r12, [rsp + 8]
    # Parse 5-byte gRPC frame header if present
    mov eax, [r12 + 12]               # data_len
    xor r14d, r14d                    # req_pb_ptr
    xor r15d, r15d                    # req_pb_len
    cmp eax, 5
    jb 1f
    lea rcx, [r12 + 16 + STRM_PATH_CAP]
    mov edx, [rcx + 1]
    bswap edx                         # u32be msg_len
    lea r8d, [edx + 5]
    cmp r8d, eax
    ja 1f
    lea r14, [rcx + 5]
    mov r15d, edx
1:  # Lookup path in asmvel_grpc_methods
    mov ebx, [r12 + 8]                # path_len
    lea r13, [rip + __start_asmvel_grpc_methods]
    lea rdx, [rip + __stop_asmvel_grpc_methods]
2:  cmp r13, rdx
    jae .Lgr_unimpl
    push rdx
    sub rsp, 8
    lea rdi, [r12 + 16]
    mov rsi, rbx
    mov rdx, [r13]
    call av_streq_cstr
    add rsp, 8
    pop rdx
    test eax, eax
    jnz 3f
    add r13, 16
    jmp 2b
3:  # Call handler(req_pb, req_len, resp_pb_buf, RESP_PB_CAP) -> rax = resp_len (or <0 = -status)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rip + grpc_resp_pb]
    mov ecx, RESP_PB_CAP
    call qword ptr [r13 + 8]
    test rax, rax
    jns .Lgr_ok
    neg rax
    mov [rsp + 24], rax
    xor eax, eax
    jmp .Lgr_send
.Lgr_unimpl:
    mov qword ptr [rsp + 24], 12      # gRPC UNIMPLEMENTED = 12
    xor eax, eax
    jmp .Lgr_send
.Lgr_ok:
    # rax = resp_pb_len
.Lgr_send:
    mov r14, rax                      # resp_pb_len
    lea rbx, [rip + grpc_wire_out]    # cursor
    mov r15, rbx                      # start
    # 1) Response HEADERS (:status 200, content-type: application/grpc)
    mov rdi, rbx
    mov esi, h2_resp_hdrs_end - h2_resp_hdrs
    mov edx, 1                        # TYPE_HEADERS
    mov ecx, 0x04                     # END_HEADERS
    mov r8d, [rsp + 16]
    call h2_put_hdr
    add rbx, 9
    mov rdi, rbx
    lea rsi, [rip + h2_resp_hdrs]
    mov ecx, h2_resp_hdrs_end - h2_resp_hdrs
    rep movsb
    mov rbx, rdi
    # 2) DATA frame(s) if grpc_status == 0 (split into <= 16384-byte HTTP/2 frames!)
    cmp qword ptr [rsp + 24], 0
    jne .Lgr_trailers
    # Prefix 5-byte gRPC message header + resp_pb into DATA frame(s)
    # Build single DATA frame if total <= 16384, else chunk at 16384
    lea r12, [r14 + 5]                # total_data_left
    xor r13d, r13d                    # pb_offset
    mov r9d, 1                        # first_chunk (emits 5-byte gRPC prefix)
.Lgr_data_loop:
    test r12, r12
    jz .Lgr_trailers
    mov r10, r12
    cmp r10, 16384
    jbe 41f
    mov r10, 16384
41: mov rdi, rbx
    mov esi, r10d
    xor edx, edx                      # TYPE_DATA
    xor ecx, ecx                      # flags = 0
    mov r8d, [rsp + 16]
    call h2_put_hdr
    add rbx, 9
    mov r11, r10                      # bytes left in this frame
    test r9d, r9d
    jz 42f
    xor r9d, r9d
    mov byte ptr [rbx], 0             # compressed = 0
    mov eax, r14d
    bswap eax
    mov [rbx + 1], eax
    add rbx, 5
    sub r11, 5
42: test r11, r11
    jz 43f
    mov rdi, rbx
    lea rsi, [rip + grpc_resp_pb]
    add rsi, r13
    mov rcx, r11
    rep movsb
    mov rbx, rdi
    add r13, r11
43: sub r12, r10
    jmp .Lgr_data_loop

.Lgr_trailers:
    # 3) Trailing HEADERS (END_STREAM | END_HEADERS = 0x05): grpc-status: <code_str>
    # Format status decimal into stack scratch [rsp+28] (use av_utoa into a small area via rbx+9+pfx)
    lea rdi, [rbx + 9]
    lea rsi, [rip + h2_trailer_pfx]
    mov ecx, h2_trailer_pfx_end - h2_trailer_pfx
    rep movsb
    # rdi now points to value length byte; format status string at rdi+1
    mov r12, rdi
    mov rdi, [rsp + 24]
    lea rsi, [r12 + 1]
    call av_utoa
    mov [r12], al                     # value length
    lea esi, [eax + 1 + (h2_trailer_pfx_end - h2_trailer_pfx)]
    mov rdi, rbx
    mov edx, 1                        # TYPE_HEADERS
    mov ecx, 0x05                     # END_STREAM | END_HEADERS
    mov r8d, [rsp + 16]
    call h2_put_hdr
    lea rbx, [rbx + 9 + rsi]
    # Flush entire response in one write!
    mov rdi, [rsp]
    mov rsi, r15
    mov rdx, rbx
    sub rdx, r15
    call av_net_write_all
    # Free stream slot
    mov rax, [rsp + 8]
    mov qword ptr [rax], 0
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Serve one HTTP/2 (h2c) gRPC connection (rdi = fd)
grpc_handle_conn:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                       # [0..23]=preface/frame hdr, [24]=flen, [32]=ftype/flags, [40]=sid
    mov rbx, rdi
    # TCP_NODELAY
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 6
    mov edx, 1
    lea r10, [rip + grpc_one]
    mov r8d, 4
    syscall
    # Read & verify 24-byte HTTP/2 preface
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 24
    call h2_read_exact
    test eax, eax
    jz .Lhc_close
    mov rdi, rsp
    lea rsi, [rip + h2_preface]
    mov edx, 24
    call av_memeq
    test eax, eax
    jz .Lhc_close
    # Reset per-connection HPACK dynamic table & stream slots
    mov qword ptr [rip + h2_dyn_tab], 0
    lea rdi, [rip + h2_streams]
    xor ecx, ecx
0:  cmp ecx, MAX_STREAMS
    jae 10f
    mov qword ptr [rdi], 0
    add rdi, STRM_SLOT_SZ
    inc ecx
    jmp 0b
10: # Send initial server SETTINGS + connection WINDOW_UPDATE
    mov rdi, rbx
    lea rsi, [rip + h2_srv_init]
    mov edx, h2_srv_init_end - h2_srv_init
    call av_net_write_all
    test rax, rax
    js .Lhc_close

.Lhc_loop:
    # Read 9-byte HTTP/2 frame header
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 9
    call h2_read_exact
    test eax, eax
    jz .Lhc_close
    movzx r12d, byte ptr [rsp]
    shl r12d, 16
    movzx eax, byte ptr [rsp + 1]
    shl eax, 8
    or r12d, eax
    movzx eax, byte ptr [rsp + 2]
    or r12d, eax                      # frame_len
    movzx r13d, byte ptr [rsp + 3]    # frame_type
    movzx r14d, byte ptr [rsp + 4]    # frame_flags
    mov r15d, [rsp + 5]
    bswap r15d
    and r15d, 0x7fffffff              # stream_id
    cmp r12d, 131072
    ja .Lhc_close
    test r12d, r12d
    jz 1f
    mov rdi, rbx
    lea rsi, [rip + h2_frame_buf]
    mov edx, r12d
    call h2_read_exact
    test eax, eax
    jz .Lhc_close
1:  cmp r13d, 4                       # SETTINGS
    je .Lf_settings
    cmp r13d, 6                       # PING
    je .Lf_ping
    cmp r13d, 8                       # WINDOW_UPDATE
    je .Lhc_loop
    cmp r13d, 7                       # GOAWAY
    je .Lhc_close
    cmp r13d, 3                       # RST_STREAM
    je .Lf_rst
    cmp r13d, 1                       # HEADERS
    je .Lf_headers
    cmp r13d, 0                       # DATA
    je .Lf_data
    jmp .Lhc_loop

.Lf_settings:
    test r14d, 0x01                   # ACK?
    jnz .Lhc_loop
    mov rdi, rbx
    lea rsi, [rip + h2_settings_ack]
    mov edx, 9
    call av_net_write_all
    jmp .Lhc_loop

.Lf_ping:
    test r14d, 0x01                   # ACK?
    jnz .Lhc_loop
    cmp r12d, 8
    jne .Lhc_loop
    lea rdi, [rsp + 16]
    mov esi, 8
    mov edx, 6                        # PING
    mov ecx, 0x01                     # ACK
    xor r8d, r8d
    call h2_put_hdr
    mov rax, [rip + h2_frame_buf]
    mov [rsp + 25], rax
    mov rdi, rbx
    lea rsi, [rsp + 16]
    mov edx, 17
    call av_net_write_all
    jmp .Lhc_loop

.Lf_rst:
    mov rdi, r15
    call h2_get_stream
    test rax, rax
    jz .Lhc_loop
    mov qword ptr [rax], 0
    jmp .Lhc_loop

.Lf_headers:
    mov rdi, r15
    call h2_get_stream
    test rax, rax
    jz .Lhc_loop
    mov [rsp + 40], rax               # slot
    lea rdi, [rip + h2_frame_buf]
    mov esi, r12d
    # Strip optional PADDED (0x08) & PRIORITY (0x20)
    test r14d, 0x08
    jz 21f
    movzx ecx, byte ptr [rdi]
    inc rdi
    dec esi
    sub esi, ecx
    js .Lhc_close
21: test r14d, 0x20
    jz 22f
    add rdi, 5
    sub esi, 5
    js .Lhc_close
22: mov rax, [rsp + 40]
    lea rdx, [rax + 16]               # slot.path
    mov ecx, STRM_PATH_CAP - 1
    lea r8, [rip + h2_dyn_tab]
    call av_hpack_extract_path
    mov rcx, [rsp + 40]
    test rax, rax
    jz 23f
    mov [rcx + 8], eax                # path_len
    mov byte ptr [rcx + 16 + rax], 0
23: test r14d, 0x01                   # END_STREAM on HEADERS?
    jz .Lhc_loop
    mov rdi, rbx
    mov rsi, rcx
    call h2_dispatch_grpc
    jmp .Lhc_loop

.Lf_data:
    mov rdi, r15
    call h2_get_stream
    test rax, rax
    jz .Lhc_loop
    mov [rsp + 40], rax               # slot
    lea rdi, [rip + h2_frame_buf]
    mov esi, r12d
    test r14d, 0x08                   # PADDED
    jz 31f
    movzx ecx, byte ptr [rdi]
    inc rdi
    dec esi
    sub esi, ecx
    js .Lhc_close
31: # Append data to slot
    mov rdx, [rsp + 40]
    mov ecx, [rdx + 12]               # cur dlen
    lea r8d, [ecx + esi]
    cmp r8d, STRM_DATA_CAP
    ja .Lhc_close
    mov [rdx + 12], r8d
    push rsi
    mov rsi, rdi
    lea rdi, [rdx + 16 + STRM_PATH_CAP + rcx]
    mov ecx, [rsp]
    rep movsb
    pop rsi
    # Send connection WINDOW_UPDATE if r12d > 0 so connection window never drains
    test r12d, r12d
    jz 32f
    lea rdi, [rsp + 16]
    mov esi, 4
    mov edx, 8                        # WINDOW_UPDATE
    xor ecx, ecx
    xor r8d, r8d                      # connection stream 0
    call h2_put_hdr
    mov eax, r12d
    bswap eax
    mov [rsp + 25], eax
    mov rdi, rbx
    lea rsi, [rsp + 16]
    mov edx, 13
    call av_net_write_all
32: test r14d, 0x01                   # END_STREAM?
    jz .Lhc_loop
    mov rdi, rbx
    mov rsi, [rsp + 40]
    call h2_dispatch_grpc
    jmp .Lhc_loop

.Lhc_close:
    mov eax, SYS_close
    mov rdi, rbx
    syscall
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

grpc_worker_loop:
    push rbx
    sub rsp, 32
    call av_db_forget
    call av_install_crash_handlers
    call av_arena_mark
    mov [rip + grpc_arena_base], rax
1:  mov dword ptr [rsp + 16], 16
    mov eax, SYS_accept4
    mov rdi, [rip + grpc_listen_fd]
    mov rsi, rsp
    lea rdx, [rsp + 16]
    mov r10d, 0x80000
    syscall
    test rax, rax
    js 1b
    mov rdi, rax
    call grpc_handle_conn
    jmp 1b

command "serve:grpc", av_serve_grpc, "Serve native HTTP/2 (h2c) gRPC (GRPC_HOST, GRPC_PORT=50051)"
.globl av_serve_grpc
av_serve_grpc:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    cstr rdi, "GRPC_HOST"
    cstr rsi, "0.0.0.0"
    call av_env_or
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov r14, rax
    mov edi, 2
    mov rsi, r14
    lea rdx, [rsp + 4]
    call inet_pton@PLT
    cmp eax, 1
    jne .Lsg_err
    cstr rdi, "GRPC_PORT"
    mov esi, 50051
    call av_env_int
    mov r13, rax
    cstr rdi, "SERVER_WORKERS"
    mov esi, 8
    call av_env_int
    cmp rax, 1
    jge 1f
    mov eax, 1
1:  cmp rax, MAX_GRPC_WORKERS
    jle 2f
    mov eax, MAX_GRPC_WORKERS
2:  mov [rip + grpc_nworkers], rax
    mov eax, SYS_socket
    mov edi, 2
    mov esi, 1 | 0x80000
    xor edx, edx
    syscall
    test rax, rax
    js .Lsg_err
    mov rbx, rax
    mov [rip + grpc_listen_fd], rax
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1
    mov edx, 2
    lea r10, [rip + grpc_one]
    mov r8d, 4
    syscall
    mov word ptr [rsp], 2
    mov eax, r13d
    xchg al, ah
    mov [rsp + 2], ax
    mov qword ptr [rsp + 8], 0
    mov eax, SYS_bind
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 16
    syscall
    test rax, rax
    js .Lsg_err
    mov eax, SYS_listen
    mov rdi, rbx
    mov esi, 1024
    syscall
    mov edi, 13
    mov esi, 1
    call grpc_set_sig
    mov edi, 15
    lea rsi, [rip + grpc_stop_handler]
    call grpc_set_sig
    mov edi, 2
    lea rsi, [rip + grpc_stop_handler]
    call grpc_set_sig
    call av_sb_reset
    cstr rdi, "\n   INFO  Asmvel native HTTP/2 (h2c) gRPC server running on ["
    call av_sb_cstr
    mov rdi, r14
    call av_sb_cstr
    mov dil, ':'
    call av_sb_char
    mov rdi, r13
    call av_sb_int
    cstr rdi, "].\n\n"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
    xor r15d, r15d
.Lsg_spawn:
    cmp r15, [rip + grpc_nworkers]
    jae .Lsg_wait
    mov eax, SYS_fork
    syscall
    test rax, rax
    js .Lsg_wait
    jz .Lsg_child
    lea rcx, [rip + grpc_wpids]
    mov [rcx + r15*8], rax
    inc r15
    jmp .Lsg_spawn
.Lsg_child:
    mov eax, 157
    mov edi, 1
    mov esi, 15
    syscall
    mov edi, 15
    xor esi, esi
    call grpc_set_sig
    mov edi, 2
    xor esi, esi
    call grpc_set_sig
    call grpc_worker_loop
    mov eax, SYS_exit_group
    xor edi, edi
    syscall
.Lsg_wait:
    cmp qword ptr [rip + grpc_stopping], 0
    jne .Lsg_ok
    mov eax, SYS_wait4
    mov rdi, -1
    lea rsi, [rsp + 24]
    xor edx, edx
    xor r10d, r10d
    syscall
    cmp rax, -4
    je .Lsg_wait
    test rax, rax
    jg .Lsg_wait
.Lsg_ok:
    xor eax, eax
    jmp 9f
.Lsg_err:
    cstr rdi, "gRPC server failed to bind.\n"
    call av_eprint_cstr
    mov eax, 1
9:  add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
