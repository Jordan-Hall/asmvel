# ============================================================================
#  packages/http/tests/HttpTest.s
#  Unit tests for asmvel/http (RFC 7541 HPACK prefix integer & codecs)
# ============================================================================
.include "asmvel.inc"

test_case "Package/HTTP", "HPACK integer encode/decode round-trips RFC 7541 Example C.1.2 (1337)", test_pkg_http_hpack_int
test_fn test_pkg_http_hpack_int
    sub rsp, 32
    # Encode 1337 with 5-bit prefix (mask=0x1f, hi=0) -> 3 bytes: 0x1f 0x9a 0x0a
    mov rdi, rsp
    mov esi, 0x1f
    xor edx, edx
    mov ecx, 1337
    call av_hpack_put_int
    mov r12, rax                      # end ptr
    sub rax, rsp
    assert_eq rax, 3, "HPACK 5-bit prefix encoding of 1337 must be 3 bytes"

    # Decode back and verify exact round-trip
    movzx edi, byte ptr [rsp]
    mov esi, 0x1f
    lea rdx, [rsp + 1]
    mov rcx, r12
    call av_hpack_int
    assert_eq rax, 1337, "av_hpack_int must decode 1337"
    add rsp, 32
end_fn

test_case "Package/HTTP", "av_compress_name maps codec IDs to standard Content-Encoding names", test_pkg_http_compress_names
test_fn test_pkg_http_compress_names
    mov edi, 1
    call av_compress_name
    mov r12, rax
    mov rdi, r12
    call av_strlen
    assert_str_eq r12, rax, "gzip", "codec 1 must map to gzip"
end_fn
