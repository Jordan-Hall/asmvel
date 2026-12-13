# app/Listeners/LogRegisteredUser.s - synchronous listener: rdi = payload, rsi = len.
# Return 0 to continue; nonzero stops later listeners (like returning false).
.include "asmvel.inc"

action LogRegisteredUser
    sub rsp, 8
    log_info "user registered"
    xor eax, eax
    add rsp, 8
    ret
