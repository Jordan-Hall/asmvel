# app/Console/Kernel.s - the task schedule
.include "asmvel.inc"

#        every(s)  handler          name
schedule 3600,     PruneSessions,   "prune-expired-sessions"
schedule 60,       QueueHeartbeat,  "queue-heartbeat"

action PruneSessions
    sub rsp, 8
    cstr rdi, "DELETE FROM sessions WHERE last_activity < unixepoch() - 7200"
    xor esi, esi
    xor edx, edx
    call av_db_run
    xor eax, eax
    add rsp, 8
    ret

action QueueHeartbeat
    sub rsp, 8
    log_info "scheduler heartbeat"
    xor eax, eax
    add rsp, 8
    ret
