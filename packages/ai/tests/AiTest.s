# ============================================================================
#  packages/ai/tests/AiTest.s
#  Unit tests for asmvel/ai (secret-scrubbed JSON diagnostic bundle)
# ============================================================================
.include "asmvel.inc"

test_case "Package/AI", "av_ai_build_diagnostic_json emits structured JSON diagnostic payload", test_pkg_ai_diag
test_fn test_pkg_ai_diag
    call av_out_reset
    call av_ai_build_diagnostic_json
    lea r12, [rip + av_out_buf]
    mov r13, [rip + av_out_len]
    assert_ne r13, 0, "diagnostic bundle must be non-empty"
    assert_contains r12, r13, "framework", "diagnostic JSON must report framework metadata"
end_fn
