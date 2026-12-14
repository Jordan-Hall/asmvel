# ============================================================================
#  packages/rpc/tests/RpcTest.s
#  Unit tests for asmvel/rpc (Protobuf varint wire encode/decode round-trip)
# ============================================================================
.include "asmvel.inc"

test_case "Package/RPC", "Protobuf varint encode/decode round-trips 150 and 1000000", test_pkg_rpc_varint
test_fn test_pkg_rpc_varint
    sub rsp, 32
    mov rdi, rsp
    mov esi, 150
    call av_pb_put_varint
    mov r12, rax
    sub rax, rsp
    assert_eq rax, 2, "varint(150) must encode to 2 bytes (0x96 0x01)"

    mov rdi, rsp
    mov rsi, r12
    call av_pb_get_varint
    assert_eq rax, 150, "varint decode must recover 150"

    mov rdi, rsp
    mov esi, 1000000
    call av_pb_put_varint
    mov r12, rax
    mov rdi, rsp
    mov rsi, r12
    call av_pb_get_varint
    assert_eq rax, 1000000, "varint decode must recover 1000000"
    add rsp, 32
end_fn
