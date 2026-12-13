# app/Rpc/PostRpc.s
# Native JSON-RPC 2.0 methods AND native HTTP/2 (h2c) gRPC + Protobuf methods!
.include "asmvel.inc"

rpc_method "posts.get",  rpc_posts_get
rpc_method "posts.ping", rpc_posts_ping

grpc_method "/realistic.PostService/GetPost", grpc_get_post
grpc_method "/realistic.PostService/Ping",    grpc_ping

# JSON-RPC 2.0: posts.ping -> {"pong":true}
action_fn rpc_posts_ping
    call            av_json_begin_obj
    cstr            rdi, "pong"
    call            av_json_key
    mov             edi, 1
    call            av_json_bool
    call            av_json_end_obj
end_fn

# JSON-RPC 2.0: posts.get({"id": N}) -> full post + eager-loaded author from MySQL
action_fn rpc_posts_get, 32
    # Extract "id" from params JSON (rdi, rsi)
    mov             r12, rdi
    mov             r13, rsi
    mov             rdi, r12
    mov             rsi, r13
    strlit          rdx, rcx, "id"
    call            av_json_get
    test            rax, rax
    jz              .Lrg_bad
    mov             r14, rax
    mov             r15, rdx
    query           Post
    mov             rbx, rax
    q_with          rbx, "author"
    q_where_eq      rbx, "id", r14, r15
    q_first_json    rbx
    test            eax, eax
    jnz             .Lrg_done
    mov             rdi, -32004
    cstr            rsi, "Post not found"
    call            av_rpc_error
    jmp             .Lrg_done
.Lrg_bad:
    mov             rdi, -32602
    cstr            rsi, "Invalid params: id required"
    call            av_rpc_error
.Lrg_done:
end_fn

# gRPC HTTP/2 + Protobuf: /realistic.PostService/Ping
# (rdi = req_pb, rsi = req_len, rdx = resp_buf, rcx = resp_cap) -> rax = resp_len
action_fn grpc_ping, 48
    mov             rbx, rdi
    lea             r12, [rdi + rsi]
    mov             r13, rdx                  # resp_buf start
    mov             r14, rdx                  # resp cursor
    strlit          r8, r9, "pong"
    mov             [rsp + 32], r8
    mov             [rsp + 40], r9
1:  cmp             rbx, r12
    jae             2f
    mov             rdi, rbx
    mov             rsi, r12
    mov             rdx, rsp
    call            av_pb_next_field
    test            rax, rax
    jz              2f
    mov             rbx, rax
    cmp             qword ptr [rsp], 1        # field 1 = message
    jne             1b
    cmp             qword ptr [rsp + 8], 2    # wire type 2 (string)
    jne             1b
    mov             rax, [rsp + 16]
    mov             rdx, [rsp + 24]
    mov             [rsp + 32], rax
    mov             [rsp + 40], rdx
    jmp             1b
2:  mov             rdi, r14
    mov             esi, 1                    # field 1: string message
    mov             rdx, [rsp + 32]
    mov             rcx, [rsp + 40]
    call            av_pb_put_bytes_field
    sub             rax, r13
end_fn

# gRPC HTTP/2 + Protobuf: /realistic.PostService/GetPost
# Decodes GetPostRequest{int64 id=1}, queries MySQL JOIN authors, encodes PostReply Protobuf!
action_fn grpc_get_post, 96
    # [0..31]=pb_field_info, [32..47]=bind[0], [48..79]=id_ascii
    mov             rbx, rdi
    lea             r12, [rdi + rsi]
    mov             r13, rdx                  # resp_buf start
    mov             qword ptr [rsp + 80], 0   # requested id
1:  cmp             rbx, r12
    jae             2f
    mov             rdi, rbx
    mov             rsi, r12
    mov             rdx, rsp
    call            av_pb_next_field
    test            rax, rax
    jz              2f
    mov             rbx, rax
    cmp             qword ptr [rsp], 1        # field 1 = id
    jne             1b
    cmp             qword ptr [rsp + 8], 0    # wire type 0 (varint)
    jne             1b
    mov             rax, [rsp + 16]
    mov             [rsp + 80], rax
    jmp             1b
2:  mov             rdi, [rsp + 80]
    test            rdi, rdi
    jle             .Lggp_notfound
    lea             rsi, [rsp + 48]
    call            av_utoa
    lea             rcx, [rsp + 48]
    mov             [rsp + 32], rcx
    mov             [rsp + 40], rax
    cstr            rdi, "SELECT p.id, p.title, p.body, p.author_id, a.username FROM posts p JOIN authors a ON a.id = p.author_id WHERE p.id = ? LIMIT 1"
    lea             rsi, [rsp + 32]
    mov             edx, 1
    call            av_db_prepare
    mov             r14, rax                  # stmt
    mov             rdi, r14
    call            av_stmt_step
    cmp             eax, SQLITE_ROW
    jne             .Lggp_close_nf
    # Encode PostReply { id=1, title=2, body=3, author_id=4, author_username=5 }
    mov             r15, r13                  # cursor
    # field 1: int64 id
    mov             rdi, r14
    xor             esi, esi
    call            av_stmt_col_int64
    mov             rdi, r15
    mov             esi, 1
    mov             rdx, rax
    call            av_pb_put_varint_field
    mov             r15, rax
    # field 2: string title
    mov             rdi, r14
    mov             esi, 1
    call            av_stmt_col_text
    mov             r12, rax
    mov             rdi, r14
    mov             esi, 1
    call            av_stmt_col_bytes
    mov             rdi, r15
    mov             esi, 2
    mov             rdx, r12
    mov             rcx, rax
    call            av_pb_put_bytes_field
    mov             r15, rax
    # field 3: string body
    mov             rdi, r14
    mov             esi, 2
    call            av_stmt_col_text
    mov             r12, rax
    mov             rdi, r14
    mov             esi, 2
    call            av_stmt_col_bytes
    mov             rdi, r15
    mov             esi, 3
    mov             rdx, r12
    mov             rcx, rax
    call            av_pb_put_bytes_field
    mov             r15, rax
    # field 4: int64 author_id
    mov             rdi, r14
    mov             esi, 3
    call            av_stmt_col_int64
    mov             rdi, r15
    mov             esi, 4
    mov             rdx, rax
    call            av_pb_put_varint_field
    mov             r15, rax
    # field 5: string author_username
    mov             rdi, r14
    mov             esi, 4
    call            av_stmt_col_text
    mov             r12, rax
    mov             rdi, r14
    mov             esi, 4
    call            av_stmt_col_bytes
    mov             rdi, r15
    mov             esi, 5
    mov             rdx, r12
    mov             rcx, rax
    call            av_pb_put_bytes_field
    mov             r15, rax
    mov             rdi, r14
    call            av_stmt_finalize
    mov             rax, r15
    sub             rax, r13                  # encoded length
    jmp             .Lggp_ret
.Lggp_close_nf:
    mov             rdi, r14
    call            av_stmt_finalize
.Lggp_notfound:
    mov             rax, -5                   # gRPC NOT_FOUND = 5
.Lggp_ret:
end_fn
