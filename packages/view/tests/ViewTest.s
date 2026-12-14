# ============================================================================
#  packages/view/tests/ViewTest.s
#  Unit tests for asmvel/view (Blade expr eval + HTML XSS escaping + AOT table)
# ============================================================================
.include "asmvel.inc"

test_case "Package/View", "av_cv_echo evaluates Blade expressions and HTML-escapes XSS tags", test_pkg_view_escape
test_fn test_pkg_view_escape
    call av_out_reset
    strlit rdi, rsi, "'<script>alert(1)</script>'"
    call av_cv_echo
    lea r12, [rip + av_out_buf]
    mov r13, [rip + av_out_len]
    assert_str_eq r12, r13, "&lt;script&gt;alert(1)&lt;/script&gt;", "av_cv_echo must evaluate and HTML-escape < and >"

    call av_compiled_view_count
    cmp rax, 0
    setge al
    movzx eax, al
    assert_eq rax, 1, "av_compiled_view_count must return non-negative count"
end_fn
