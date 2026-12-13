# ============================================================================
#  app/Rpc/ArenaGrpc.s - HttpArena unary gRPC: /benchmark.BenchmarkService/GetSum
#  SumRequest { int32 a = 1; int32 b = 2; } -> SumReply { int32 result = 1; }
# ============================================================================
.include "asmvel.inc"

grpc_method "/benchmark.BenchmarkService/GetSum", arena_grpc_get_sum

action_fn arena_grpc_get_sum, 48
    # [0..31] = pb_field_info, r13 = resp_buf, r14 = a, r15 = b
    mov             rbx, rdi
    lea             r12, [rdi + rsi]
    mov             r13, rdx
    xor             r14d, r14d
    xor             r15d, r15d
1:  cmp             rbx, r12
    jae             2f
    mov             rdi, rbx
    mov             rsi, r12
    mov             rdx, rsp
    call            av_pb_next_field
    test            rax, rax
    jz              2f
    mov             rbx, rax
    cmp             qword ptr [rsp + 8], 0    # wire_type == varint
    jne             1b
    cmp             qword ptr [rsp], 1        # field 1 = a
    jne             11f
    mov             r14d, [rsp + 16]
    jmp             1b
11: cmp             qword ptr [rsp], 2        # field 2 = b
    jne             1b
    mov             r15d, [rsp + 16]
    jmp             1b
2:  add             r14d, r15d                # int32 sum (two's complement)
    movsxd          rdx, r14d
    mov             rdi, r13
    mov             esi, 1                    # field 1 = result
    call            av_pb_put_varint_field
    sub             rax, r13                  # encoded bytes
end_fn
