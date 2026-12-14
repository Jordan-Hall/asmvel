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

test_case "Package/Storage", "multi-disk registry isolates named disks & S3/R2 configs without .env", test_pkg_storage_multidisk
test_fn test_pkg_storage_multidisk
    storage_register_disk "tenant_a", "local", "/tmp/asmvel_disk_a"
    assert_eq rax, 0, "register tenant_a disk must succeed"
    storage_register_disk "tenant_b", "local", "/tmp/asmvel_disk_b"
    assert_eq rax, 0, "register tenant_b disk must succeed"
    storage_register_disk "tenant_r2", "s3", "acme-uploads"
    assert_eq rax, 0, "register tenant_r2 S3 disk must succeed"
    cstr rdi, "tenant_r2"
    cstr rsi, "https://acct.r2.cloudflarestorage.com"
    cstr rdx, "auto"
    cstr rcx, "r2_key_123"
    cstr r8, "r2_secret_456"
    call av_storage_disk_s3_config
    assert_eq rax, 0, "av_storage_disk_s3_config must succeed"

    # Write into tenant_a, verify it does NOT exist in tenant_b
    storage_use_disk "tenant_a"
    strlit r12, r13, "doc.txt"
    strlit r14, r15, "alpha-secret"
    storage_write r12, r13, r14, r15
    storage_exists r12, r13
    assert_eq rax, 1, "doc.txt must exist on tenant_a"

    storage_use_disk "tenant_b"
    storage_exists r12, r13
    assert_eq rax, 0, "tenant_a file must NOT leak into tenant_b"

    # Clean up and restore default
    storage_use_disk "tenant_a"
    storage_delete r12, r13
    storage_use_disk "default"
    assert_eq rax, 0, "restoring default disk must succeed"
end_fn
