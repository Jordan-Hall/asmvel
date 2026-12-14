# ============================================================================
#  packages/queue/tests/QueueTest.s
#  Unit tests for asmvel/queue (dispatch job into SQLite queue table)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Queue", "av_dispatch enqueues a job payload into the jobs table", test_pkg_queue_dispatch
test_fn test_pkg_queue_dispatch
    cstr rdi, "CREATE TABLE IF NOT EXISTS jobs (id INTEGER PRIMARY KEY AUTOINCREMENT, queue TEXT NOT NULL DEFAULT 'default', job TEXT NOT NULL, payload TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, reserved_at INTEGER, available_at INTEGER NOT NULL, created_at INTEGER NOT NULL)"
    call av_db_exec
    cstr rdi, "unit_dummy_job"
    strlit rsi, rdx, "{\"ok\":true}"
    call av_dispatch
    assert_eq rax, 0, "av_dispatch must return 0 on success"
    cstr rdi, "DELETE FROM jobs WHERE job = 'unit_dummy_job'"
    call av_db_exec
end_fn
