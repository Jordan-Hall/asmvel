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

test_case "Package/TLS", "TLS SIGHUP live reload & multi-domain SNI registry initialize cleanly", test_pkg_tls_sni_and_reload
test_fn test_pkg_tls_sni_and_reload
    call av_tls_sni_count
    assert_eq rax, 0, "SNI table starts empty before virtual hosts are registered"
    # Calling av_tls_reload_certs before server starts returns -1 cleanly (no crash)
    call av_tls_reload_certs
    assert_eq rax, -1, "av_tls_reload_certs returns -1 when no SSL_CTX is active"
    # Calling av_tls_register_sni with missing cert path returns -1 cleanly (frees SSL_CTX)
    cstr rdi, "api.example.com"
    cstr rsi, "/nonexistent/cert.pem"
    cstr rdx, "/nonexistent/key.pem"
    call av_tls_register_sni
    assert_eq rax, -1, "av_tls_register_sni rejects missing cert files cleanly"
    call av_tls_sni_count
    assert_eq rax, 0, "failed SNI registration must not increment SNI count"
end_fn
