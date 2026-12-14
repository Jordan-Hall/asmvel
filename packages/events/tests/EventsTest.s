# ============================================================================
#  packages/events/tests/EventsTest.s
#  Unit tests for asmvel/events (listener registration & synchronous dispatch)
# ============================================================================
.include "asmvel.inc"

.bss
.balign 8
evt_test_calls: .skip 8

.text
listen "unit.ping", unit_evt_listener

action_fn unit_evt_listener
    inc qword ptr [rip + evt_test_calls]
    xor eax, eax
end_fn

test_case "Package/Events", "av_event dispatches registered listeners and returns listener count", test_pkg_events_dispatch
test_fn test_pkg_events_dispatch
    mov qword ptr [rip + evt_test_calls], 0
    cstr rdi, "unit.ping"
    strlit rsi, rdx, "payload"
    call av_event
    assert_eq rax, 1, "av_event should invoke 1 registered listener"
    mov rax, [rip + evt_test_calls]
    assert_eq rax, 1, "listener callback must have executed once"
end_fn
