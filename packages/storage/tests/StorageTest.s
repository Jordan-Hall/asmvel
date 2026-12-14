# ============================================================================
#  packages/storage/tests/StorageTest.s
#  Unit tests for asmvel/storage (write, exists, get, delete)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Storage", "storage_write, storage_exists, storage_get, and storage_delete work end to end", test_pkg_storage_crud
test_fn test_pkg_storage_crud
    strlit r12, r13, "unit-test-note.txt"
    strlit r14, r15, "stored-by-asmvel-unit-test"
    storage_write r12, r13, r14, r15

    storage_exists r12, r13
    assert_eq rax, 1, "storage_exists must return 1 after storage_write"

    storage_get r12, r13
    assert_str_eq rax, rdx, "stored-by-asmvel-unit-test", "storage_get must return exact bytes"

    storage_delete r12, r13
    storage_exists r12, r13
    assert_eq rax, 0, "storage_exists must return 0 after storage_delete"
end_fn
