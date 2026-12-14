# ============================================================================
#  packages/console/tests/ConsoleTest.s
#  Unit tests for asmvel/console (argv access & CLI flag helpers)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Console", "av_arg_n safely returns (0,0) for out-of-range argv index", test_pkg_console_argv
test_fn test_pkg_console_argv
    mov edi, 9999
    call av_arg_n
    mov r12, rdx
    assert_eq rax, 0, "out-of-range argv index must return NULL ptr"
    assert_eq r12, 0, "out-of-range argv index must return 0 length"
end_fn
