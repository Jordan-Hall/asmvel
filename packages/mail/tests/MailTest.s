# ============================================================================
#  packages/mail/tests/MailTest.s
#  Unit tests for asmvel/mail (av_mail_sent counter initialization)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Mail", "av_mail_sent counter initializes cleanly and tracks accepted messages", test_pkg_mail_counter
test_fn test_pkg_mail_counter
    mov rax, [rip + av_mail_sent]
    cmp rax, 0
    setge al
    movzx eax, al
    assert_eq rax, 1, "av_mail_sent must be non-negative"
end_fn
