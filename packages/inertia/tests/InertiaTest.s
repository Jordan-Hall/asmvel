# ============================================================================
#  packages/inertia/tests/InertiaTest.s
#  Unit tests for asmvel/inertia (HTML5 data-page shell rendering)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Inertia", "av_inertia_render emits HTML5 data-page payload with component name", test_pkg_inertia_render
test_fn test_pkg_inertia_render
    call av_out_reset
    cstr rdi, "Dashboard"
    strlit rsi, rdx, "{\"user\":\"Alice\"}"
    call av_inertia_render
    lea r12, [rip + av_out_buf]
    mov r13, [rip + av_out_len]
    assert_contains r12, r13, "Dashboard", "Inertia output must contain component name"
    assert_contains r12, r13, "Alice", "Inertia output must contain props value"
end_fn
