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

test_case "Package/HTTP", "Server-Timing header emitted when enabled and omitted when disabled", test_pkg_http_server_timing
test_fn test_pkg_http_server_timing
    sub rsp, 1056                     # [0..7] pipe fds[2], [16..1039] read buf
    # 1) Enabled: should emit Server-Timing: app;dur=
    mov eax, 22                       # SYS_pipe
    mov rdi, rsp
    syscall
    assert_eq rax, 0, "pipe() must succeed"
    call av_http_reset
    call av_out_reset
    mov edi, 1
    call av_server_timing_set
    call av_now_us
    mov [rip + av_req_start_us], rax
    cstr rdi, "ok"
    call av_out_cstr
    mov edi, [rsp + 4]                # write end
    call av_send
    mov eax, SYS_close
    mov edi, [rsp + 4]
    syscall
    mov eax, SYS_read
    mov edi, [rsp + 0]                # read end
    lea rsi, [rsp + 16]
    mov edx, 1024
    syscall
    mov r12, rax
    mov eax, SYS_close
    mov edi, [rsp + 0]
    syscall
    lea rdi, [rsp + 16]
    mov rsi, r12
    strlit rdx, rcx, "Server-Timing: app;dur="
    call av_find
    cmp rax, 0
    setge bl
    movzx rbx, bl
    assert_eq rbx, 1, "response must include Server-Timing header when enabled"

    # 2) Disabled: must NOT emit Server-Timing
    mov eax, 22                       # SYS_pipe
    mov rdi, rsp
    syscall
    assert_eq rax, 0, "second pipe() must succeed"
    call av_http_reset
    call av_out_reset
    xor edi, edi
    call av_server_timing_set
    call av_now_us
    mov [rip + av_req_start_us], rax
    cstr rdi, "ok"
    call av_out_cstr
    mov edi, [rsp + 4]
    call av_send
    mov eax, SYS_close
    mov edi, [rsp + 4]
    syscall
    mov eax, SYS_read
    mov edi, [rsp + 0]
    lea rsi, [rsp + 16]
    mov edx, 1024
    syscall
    mov r12, rax
    mov eax, SYS_close
    mov edi, [rsp + 0]
    syscall
    lea rdi, [rsp + 16]
    mov rsi, r12
    strlit rdx, rcx, "Server-Timing:"
    call av_find
    assert_eq rax, -1, "response must omit Server-Timing when disabled"
    add rsp, 1056
end_fn
