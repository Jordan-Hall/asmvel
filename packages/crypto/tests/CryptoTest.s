# ============================================================================
#  packages/crypto/tests/CryptoTest.s
#  Unit tests for asmvel/crypto (NIST FIPS 180-4 SHA-256 & IETF RFC 4231 HMAC)
# ============================================================================
.include "asmvel.inc"

.section .rodata
# Official NIST FIPS 180-4 SHA-256("") digest
sha256_empty_exp:
    .byte 0xe3,0xb0,0xc4,0x42,0x98,0xfc,0x1c,0x14
    .byte 0x9a,0xfb,0xf4,0xc8,0x99,0x6f,0xb9,0x24
    .byte 0x27,0xae,0x41,0xe4,0x64,0x9b,0x93,0x4c
    .byte 0xa4,0x95,0x99,0x1b,0x78,0x52,0xb8,0x55

# Official IETF RFC 4231 Test Case 2: HMAC-SHA256("Jefe", "what do ya want for nothing?")
rfc4231_tc2_exp:
    .byte 0x5b,0xdc,0xc1,0x46,0xbf,0x60,0x75,0x4e
    .byte 0x6a,0x04,0x24,0x26,0x08,0x95,0x75,0xc7
    .byte 0x5a,0x00,0x3f,0x08,0x9d,0x27,0x39,0x83
    .byte 0x9d,0xec,0x58,0xb9,0x64,0xec,0x38,0x43
.text

test_case "Package/Crypto", "SHA-256('') matches NIST FIPS 180-4 empty-string vector", test_pkg_crypto_sha256_empty
test_fn test_pkg_crypto_sha256_empty
    sub rsp, 48
    strlit rdi, rsi, ""
    mov rdx, rsp
    call av_sha256
    mov rdi, rsp
    lea rsi, [rip + sha256_empty_exp]
    mov edx, 32
    call av_memeq_ct
    add rsp, 48
    assert_eq rax, 1, "SHA-256('') must match NIST FIPS 180-4 vector"
end_fn

test_case "Package/Crypto", "HMAC-SHA256('Jefe', 'what do ya want for nothing?') matches IETF RFC 4231 TC2", test_pkg_crypto_hmac_rfc4231
test_fn test_pkg_crypto_hmac_rfc4231
    sub rsp, 48
    strlit rdi, rsi, "Jefe"
    strlit rdx, rcx, "what do ya want for nothing?"
    mov r8, rsp
    call av_hmac_sha256
    mov rdi, rsp
    lea rsi, [rip + rfc4231_tc2_exp]
    mov edx, 32
    call av_memeq_ct
    add rsp, 48
    assert_eq rax, 1, "HMAC-SHA256 must match IETF RFC 4231 Test Case 2"
end_fn
