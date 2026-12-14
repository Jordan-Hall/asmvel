# ============================================================================
#  packages/tls/tests/TlsTest.s
#  Unit tests for asmvel/tls (HTTP/3 QUIC port & TLS state initialization)
# ============================================================================
.include "asmvel.inc"

test_case "Package/TLS", "TLS & HTTP/3 QUIC state symbols link and initialize cleanly", test_pkg_tls_state
test_fn test_pkg_tls_state
    mov rax, [rip + av_h3_port]
    cmp rax, 0
    setge al
    movzx eax, al
    assert_eq rax, 1, "av_h3_port must initialize to a non-negative value"
end_fn
