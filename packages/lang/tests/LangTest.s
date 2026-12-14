# ============================================================================
#  packages/lang/tests/LangTest.s
#  Unit tests for asmvel/lang (translation lookup & key fallback)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Lang", "av_trans returns key unchanged when no translation override exists", test_pkg_lang_fallback
test_fn test_pkg_lang_fallback
    strlit rdi, rsi, "Untranslated test phrase"
    call av_trans
    assert_str_eq rax, rdx, "Untranslated test phrase", "av_trans must fall back to original key"
end_fn
