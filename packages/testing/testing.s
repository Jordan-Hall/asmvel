# ============================================================================
#  packages/testing/testing.s - Pure-Assembly Unit & In-Process E2E HTTP
#                               Testing Framework (`test:run`)
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_tests
.weak __stop_asmvel_tests
.weak av_pal_clock_ns
.weak av_db_open

command "test:run", cmd_test_run, "Run all registered pure-assembly unit & E2E tests [--filter=TEXT]"

.equ TEST_DESC_SIZE, 24               # [0]=suite_cstr, [8]=name_cstr, [16]=fn_ptr
.equ MAX_PEND_HDRS,  16

.bss
.balign 16
av_test_cur_fail:   .skip 8           # non-zero if current test failed
av_test_passed:     .skip 8
av_test_failed:     .skip 8
av_test_assertions: .skip 8
av_test_fail_msg:   .skip 8           # C string pointer
av_test_fail_act:   .skip 8
av_test_fail_exp:   .skip 8
av_test_fail_kind:  .skip 8           # 0=none, 1=int, 2=str/bool
pend_hdr_cnt:       .skip 8
pend_hdrs:          .skip MAX_PEND_HDRS * 32   # (np, nl, vp, vl)
test_arena_mark:    .skip 8

.text

### Record assertion failure (internal helper).
test_record_fail:
    cmp qword ptr [rip + av_test_cur_fail], 0
    jne 9f                            # keep first failure message
    mov qword ptr [rip + av_test_cur_fail], 1
    mov [rip + av_test_fail_kind], rdi
    mov [rip + av_test_fail_msg], rsi
    mov [rip + av_test_fail_act], rdx
    mov [rip + av_test_fail_exp], rcx
9:  ret

### Assert two 64-bit integers are equal: av_assert_eq(rdi=actual, rsi=expected, rdx=msg_cstr)
.globl av_assert_eq
av_assert_eq:
    inc qword ptr [rip + av_test_assertions]
    cmp rdi, rsi
    je 9f
    mov rcx, rsi
    mov rsi, rdx
    mov rdx, rdi
    mov edi, 1
    jmp test_record_fail
9:  ret

### Assert two 64-bit integers are NOT equal: av_assert_ne(rdi=actual, rsi=not_expected, rdx=msg_cstr)
.globl av_assert_ne
av_assert_ne:
    inc qword ptr [rip + av_test_assertions]
    cmp rdi, rsi
    jne 9f
    mov rcx, rsi
    mov rsi, rdx
    mov rdx, rdi
    mov edi, 2
    jmp test_record_fail
9:  ret

### Assert condition is non-zero: av_assert_true(rdi=cond, rsi=msg_cstr)
.globl av_assert_true
av_assert_true:
    inc qword ptr [rip + av_test_assertions]
    test rdi, rdi
    jnz 9f
    xor edx, edx
    mov ecx, 1
    mov edi, 2
    jmp test_record_fail
9:  ret

### Assert slice (rdi, rsi) equals (rdx, rcx): av_assert_str_eq(rdi, rsi, rdx, rcx, r8=msg_cstr)
.globl av_assert_str_eq
av_assert_str_eq:
    push rbx
    mov rbx, r8
    inc qword ptr [rip + av_test_assertions]
    call av_streq
    test rax, rax
    jnz 9f
    mov edi, 2
    mov rsi, rbx
    xor edx, edx
    xor ecx, ecx
    call test_record_fail
9:  pop rbx
    ret

### Assert haystack (rdi, rsi) contains needle (rdx, rcx): av_assert_contains(rdi, rsi, rdx, rcx, r8=msg_cstr)
.globl av_assert_contains
av_assert_contains:
    push rbx
    mov rbx, r8
    inc qword ptr [rip + av_test_assertions]
    call av_find
    test rax, rax
    jns 9f
    mov edi, 2
    mov rsi, rbx
    xor edx, edx
    xor ecx, ecx
    call test_record_fail
9:  pop rbx
    ret

### Queue a custom request header for the next in-process HTTP test call.
# av_test_with_header(rdi=name_p, rsi=name_l, rdx=val_p, rcx=val_l)
.globl av_test_with_header
av_test_with_header:
    mov rax, [rip + pend_hdr_cnt]
    cmp rax, MAX_PEND_HDRS
    jae 9f
    shl rax, 5
    lea r8, [rip + pend_hdrs]
    add r8, rax
    mov [r8], rdi
    mov [r8 + 8], rsi
    mov [r8 + 16], rdx
    mov [r8 + 24], rcx
    inc qword ptr [rip + pend_hdr_cnt]
9:  ret

### Dispatch an in-process E2E HTTP request through the full Asmvel pipeline.
# av_test_http(rdi=method_p, rsi=method_l, rdx=path_p, rcx=path_l, r8=body_p, r9=body_l)
.globl av_test_http
av_test_http:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov [rsp + 0], rdi                # method_p
    mov [rsp + 8], rsi                # method_l
    mov [rsp + 16], rdx               # path_p
    mov [rsp + 24], rcx               # path_l
    mov [rsp + 32], r8                # body_p
    mov [rsp + 40], r9                # body_l

    mov rdi, [rip + test_arena_mark]
    call av_request_reset
    call av_http_clear_req_hdrs
    # Default Host: 127.0.0.1
    strlit rdi, rsi, "Host"
    strlit rdx, rcx, "127.0.0.1"
    call av_http_add_req_hdr
    # Apply queued headers and reset queue
    xor r12d, r12d
    mov r13, [rip + pend_hdr_cnt]
    mov qword ptr [rip + pend_hdr_cnt], 0
1:  cmp r12, r13
    jae 2f
    mov rax, r12
    shl rax, 5
    lea rbx, [rip + pend_hdrs]
    add rbx, rax
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    mov rdx, [rbx + 16]
    mov rcx, [rbx + 24]
    call av_http_add_req_hdr
    inc r12
    jmp 1b
2:  mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    call av_http_set_method
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call av_http_set_path
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call av_http_set_body
    call av_dispatch_request

    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Dispatch an in-process JSON HTTP request (adds Accept & Content-Type: application/json).
.globl av_test_http_json
av_test_http_json:
    push rdi
    push rsi
    push rdx
    push rcx
    push r8
    push r9
    sub rsp, 8
    strlit rdi, rsi, "Accept"
    strlit rdx, rcx, "application/json"
    call av_test_with_header
    strlit rdi, rsi, "Content-Type"
    strlit rdx, rcx, "application/json"
    call av_test_with_header
    add rsp, 8
    pop r9
    pop r8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
    jmp av_test_http

### Assert last in-process HTTP response status code equals rdi.
.globl av_assert_status
av_assert_status:
    push rbx
    mov rbx, rdi
    call av_resp_status_get
    mov rdi, rax
    mov rsi, rbx
    cstr rdx, "HTTP status mismatch"
    call av_assert_eq
    pop rbx
    ret

### Assert last in-process HTTP response body contains (rdi=ndl_p, rsi=ndl_l).
.globl av_assert_body_contains
av_assert_body_contains:
    mov rdx, rdi
    mov rcx, rsi
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    cstr r8, "Response body did not contain expected substring"
    jmp av_assert_contains

### Assert last in-process HTTP response headers contain (rdi=ndl_p, rsi=ndl_l).
.globl av_assert_header_contains
av_assert_header_contains:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_resp_hdrs_get             # rax=hdrs_p, rdx=hdrs_l
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rbx
    mov rcx, r12
    cstr r8, "Response headers did not contain expected text"
    call av_assert_contains
    add rsp, 8
    pop r12
    pop rbx
    ret

### Assert last in-process HTTP Content-Type contains (rdi=ndl_p, rsi=ndl_l).
.globl av_assert_ctype_contains
av_assert_ctype_contains:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    call av_resp_ctype_get
    mov r13, rax
    mov rdi, r13
    call av_strlen
    mov rdi, r13
    mov rsi, rax
    mov rdx, rbx
    mov rcx, r12
    cstr r8, "Response Content-Type mismatch"
    call av_assert_contains
    pop r13
    pop r12
    pop rbx
    ret

# Print integer rdi to stdout
test_print_int:
    push rbx
    sub rsp, 32
    mov rsi, rsp
    call av_itoa                      # rax = len
    mov edi, 1
    mov rsi, rsp
    mov rdx, rax
    call av_write_all
    add rsp, 32
    pop rbx
    ret

# CLI command: `test:run [--filter=TEXT]`
cmd_test_run:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    # [0]=filter_p, [8]=filter_l, [16]=last_suite_cstr, [24]=t_start_ns, [32]=total_start_ns

    mov qword ptr [rip + av_test_passed], 0
    mov qword ptr [rip + av_test_failed], 0
    mov qword ptr [rip + av_test_assertions], 0
    mov qword ptr [rsp + 16], 0

    # Optional --filter=TEXT
    cstr rdi, "--filter"
    call av_option
    mov [rsp + 0], rax
    mov [rsp + 8], rdx

    # Open DB if linked so feature tests can query models seamlessly
    mov rax, [rip + av_db_open@GOTPCREL]
    test rax, rax
    jz 10f
    call rax
10:
    # Save post-init arena mark so av_request_reset preserves startup .env/DB state
    call av_arena_mark
    mov [rip + test_arena_mark], rax

    cstr rdi, "\n  Asmvel Pure-Assembly Test Runner (v0.1.0)\n  =========================================\n"
    call av_print_cstr

    xor eax, eax
    mov rcx, [rip + av_pal_clock_ns@GOTPCREL]
    test rcx, rcx
    jz 11f
    call rcx
11: mov [rsp + 32], rax

    lea r12, [rip + __start_asmvel_tests]
    lea r13, [rip + __stop_asmvel_tests]

.Ltr_loop:
    cmp r12, r13
    jae .Ltr_done
    mov r14, [r12 + 0]                # suite_cstr
    mov r15, [r12 + 8]                # name_cstr
    mov rbx, [r12 + 16]               # fn_ptr

    # Apply --filter if present
    cmp qword ptr [rsp + 8], 0
    je .Ltr_run
    mov rdi, r14
    call av_strlen
    mov rdi, r14
    mov rsi, rax
    mov rdx, [rsp + 0]
    mov rcx, [rsp + 8]
    call av_find_ci
    test rax, rax
    jns .Ltr_run
    mov rdi, r15
    call av_strlen
    mov rdi, r15
    mov rsi, rax
    mov rdx, [rsp + 0]
    mov rcx, [rsp + 8]
    call av_find_ci
    test rax, rax
    js .Ltr_next

.Ltr_run:
    # Print suite header when suite changes
    mov rdi, [rsp + 16]
    test rdi, rdi
    jz 20f
    mov rsi, r14
    call av_strlen
    mov rcx, rax
    mov rdi, [rsp + 16]
    call av_strlen
    mov rdi, [rsp + 16]
    mov rsi, rax
    mov rdx, r14
    call av_streq
    test rax, rax
    jnz 21f
20: mov [rsp + 16], r14
    cstr rdi, "\n  "
    call av_print_cstr
    mov rdi, r14
    call av_print_cstr
    cstr rdi, "\n"
    call av_print_cstr
21:
    mov qword ptr [rip + av_test_cur_fail], 0
    mov qword ptr [rip + av_test_fail_kind], 0
    mov qword ptr [rip + pend_hdr_cnt], 0

    xor eax, eax
    mov rcx, [rip + av_pal_clock_ns@GOTPCREL]
    test rcx, rcx
    jz 22f
    call rcx
22: mov [rsp + 24], rax

    call rbx                          # run test_case function!

    xor eax, eax
    mov rcx, [rip + av_pal_clock_ns@GOTPCREL]
    test rcx, rcx
    jz 23f
    call rcx
23: sub rax, [rsp + 24]
    xor edx, edx
    mov rcx, 1000
    div rcx                           # elapsed microseconds in rax
    mov rbx, rax

    cmp qword ptr [rip + av_test_cur_fail], 0
    jne .Ltr_fail

    inc qword ptr [rip + av_test_passed]
    cstr rdi, "    \033[32mPASS\033[0m  "
    call av_print_cstr
    mov rdi, r15
    call av_print_cstr
    cstr rdi, " \033[90m("
    call av_print_cstr
    mov rdi, rbx
    call test_print_int
    cstr rdi, " us)\033[0m\n"
    call av_print_cstr
    jmp .Ltr_next

.Ltr_fail:
    inc qword ptr [rip + av_test_failed]
    cstr rdi, "    \033[31mFAIL\033[0m  "
    call av_print_cstr
    mov rdi, r15
    call av_print_cstr
    cstr rdi, "\n          -> "
    call av_print_cstr
    mov rdi, [rip + av_test_fail_msg]
    test rdi, rdi
    jz 29f
    call av_print_cstr
29: cmp qword ptr [rip + av_test_fail_kind], 1
    jne 30f
    cstr rdi, " (actual="
    call av_print_cstr
    mov rdi, [rip + av_test_fail_act]
    call test_print_int
    cstr rdi, ", expected="
    call av_print_cstr
    mov rdi, [rip + av_test_fail_exp]
    call test_print_int
    cstr rdi, ")"
    call av_print_cstr
30: cstr rdi, "\n"
    call av_print_cstr

.Ltr_next:
    add r12, TEST_DESC_SIZE
    jmp .Ltr_loop

.Ltr_done:
    xor eax, eax
    mov rcx, [rip + av_pal_clock_ns@GOTPCREL]
    test rcx, rcx
    jz 40f
    call rcx
40: sub rax, [rsp + 32]
    xor edx, edx
    mov rcx, 1000000
    div rcx                           # elapsed ms
    mov rbx, rax

    cstr rdi, "\n  Tests:      "
    call av_print_cstr
    mov rdi, [rip + av_test_passed]
    call test_print_int
    cstr rdi, " passed, "
    call av_print_cstr
    mov rdi, [rip + av_test_failed]
    call test_print_int
    cstr rdi, " failed ("
    call av_print_cstr
    mov rdi, [rip + av_test_assertions]
    call test_print_int
    cstr rdi, " assertions in "
    call av_print_cstr
    mov rdi, rbx
    call test_print_int
    cstr rdi, " ms)\n\n"
    call av_print_cstr

    xor eax, eax
    cmp qword ptr [rip + av_test_failed], 0
    je 99f
    mov eax, 1
99: add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
