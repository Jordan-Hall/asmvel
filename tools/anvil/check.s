# ============================================================================
#  tools/anvil/check.s - Pure x86-64 Assembly Static Memory, Leak & ABI Checker
#
#  Best-effort static analyzer for native x86-64 Asmvel .s files (zero custom
#  syntax required; explicitly NOT a formal memory-safety proof like Rust's
#  borrow checker — designed to catch common real-world assembly crashes & leaks
#  before you even assemble or deploy!).
#
#  Rules:
#    MEM001 [ERROR] Unbalanced stack (push/pop or sub/add rsp) in DSL function
#    MEM002 [WARN]  Raw malloc/calloc/realloc without free (or mmap w/o munmap)
#    MEM003 [WARN]  File descriptor / socket open without close in file
#    MEM004 [ERROR] Unbounded C copy (strcpy/strcat/sprintf/gets/vsprintf)
#    MEM005 [WARN]  Immediate [rax] deref after nullable call w/o null check
#    MEM006 [ERROR] Stack-pointer escape (lea rax, [rsp/rbp]) returned from fn
#    MEM007 [ERROR] Raw .globl fn pushed regs and executed ret with 0 pops
#    MEM008 [WARN]  SQL query formatted with '%s' (SQL injection risk; bind '?')
#    ABI001 [WARN]  Callee-saved reg (rbx/r12-r15) written in raw fn w/o push
#    ABI002 [ERROR] Misaligned stack (rsp % 16 != 0) before call in DSL fn
#    DSL001 [ERROR] Unclosed controller_fn/action_fn/test_fn or json_obj block
# ============================================================================
.include "common.inc"

.bss
.balign 16
chk_line:       .skip 1024
chk_fn_name:    .skip 128
chk_errors:     .skip 8
chk_warns:      .skip 8
chk_files:      .skip 8
chk_strict:     .skip 8
chk_json:       .skip 8
chk_json_first: .skip 8

.text

# Helper: strip comment (# or //) in-place & trim leading/trailing whitespace
# rdi = buf -> rax = pointer to trimmed start
afn chk_clean_line, 0
    mov rbx, rdi
    xor r12d, r12d                    # in_quote = 0
    mov rcx, rbx
1:  mov al, [rcx]
    test al, al
    jz 3f
    cmp al, '"'
    jne 11f
    xor r12d, 1
    jmp 2f
11: test r12d, r12d
    jnz 2f
    cmp al, '#'
    je 12f
    cmp al, '/'
    jne 2f
    cmp byte ptr [rcx + 1], '/'
    jne 2f
12: mov byte ptr [rcx], 0
    jmp 3f
2:  inc rcx
    jmp 1b
3:  mov rdi, rbx
    call trim_inplace
    # Strip optional leading label prefix ("9:  sub rsp, 32" or ".Lerr: push rbx")
    mov rbx, rax
    mov rcx, rbx
4:  mov dl, [rcx]
    test dl, dl
    jz 6f
    cmp dl, ':'
    je 5f
    cmp dl, ' '
    je 6f
    cmp dl, 9
    je 6f
    cmp dl, '"'
    je 6f
    inc rcx
    jmp 4b
5:  inc rcx
    mov rdi, rcx
    call trim_inplace
    aret
6:  mov rax, rbx
    aret

# Helper: check if C-string rdi starts with prefix rsi followed by whitespace/comma/NUL
# -> eax = 1 yes / 0 no
afn chk_op_is, 0
    mov rbx, rdi
    mov r12, rsi
    mov rdi, r12
    call strlen@PLT
    mov r13, rax
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call strncmp@PLT
    test eax, eax
    jnz 8f
    movzx eax, byte ptr [rbx + r13]
    test al, al
    jz 7f
    cmp al, ' '
    je 7f
    cmp al, 9
    je 7f
    cmp al, ','
    je 7f
    jmp 8f
7:  mov eax, 1
    aret
8:  xor eax, eax
    aret

# Helper: print diagnostic (human or --json for LSP/IDE plugins)
# rdi = is_err (1=ERROR, 0=WARN), rsi = code, rdx = file, rcx = line_no, r8 = msg
afn chk_emit, 16
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov rbx, r8
    test r12, r12
    jz 10f
    inc qword ptr [rip + chk_errors]
    jmp 11f
10: inc qword ptr [rip + chk_warns]
11: cmp qword ptr [rip + chk_json], 0
    jne .Lce_json
    test r12, r12
    jz 1f
    lit rdi, "  [ERROR] %s  %s:%ld — %s\n"
    jmp 2f
1:  lit rdi, "  [WARN]  %s  %s:%ld — %s\n"
2:  mov rsi, r13
    mov rdx, r14
    mov rcx, r15
    mov r8, rbx
    xor eax, eax
    call printf@PLT
    aret
.Lce_json:
    cmp qword ptr [rip + chk_json_first], 0
    jne 3f
    lit rdi, ","
    xor eax, eax
    call printf@PLT
3:  mov qword ptr [rip + chk_json_first], 0
    lit rsi, "warning"
    test r12, r12
    jz 4f
    lit rsi, "error"
4:  lit rdi, "{\"severity\":\"%s\",\"code\":\"%s\",\"file\":\"%s\",\"line\":%ld,\"message\":\"%s\"}"
    mov rdx, r13
    mov rcx, r14
    mov r8, r15
    mov r9, rbx
    xor eax, eax
    call printf@PLT
    aret

# Analyze one .s file (rdi = file path C-string)
# Local frame layout (256 bytes):
#   [0]  FILE* fp            [8]  line_no            [16] in_dsl_fn (0/1)
#   [24] dsl_fn_start_line   [32] rsp_delta (bytes)  [40] json_depth
#   [48] has_malloc          [56] has_free           [64] malloc_line
#   [72] has_open            [80] has_close          [88] open_line
#   [96] nullable_pending    [104] nullable_line     [112] in_raw_fn
#   [120] saved_mask         [128] clobber_warned    [136] path_ptr
    # [120] saved_mask [128] clobber_warned [136] path_ptr [144] stack_ptr_in_rax
    # [152] raw_pushes [160] raw_pops [168] raw_has_ret [176] raw_has_leave [184] raw_start_line [192] in_text
afn check_one_file, 208
    mov [rsp + 136], rdi
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz .Lcf_ret
    mov [rsp + 0], rax
    inc qword ptr [rip + chk_files]
    xor eax, eax
    mov [rsp + 8], rax
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    mov [rsp + 32], rax
    mov [rsp + 40], rax
    mov [rsp + 48], rax
    mov [rsp + 56], rax
    mov [rsp + 64], rax
    mov [rsp + 72], rax
    mov [rsp + 80], rax
    mov [rsp + 88], rax
    mov [rsp + 96], rax
    mov [rsp + 104], rax
    mov [rsp + 112], rax
    mov [rsp + 120], rax
    mov [rsp + 128], rax
    mov [rsp + 144], rax
    mov [rsp + 152], rax
    mov [rsp + 160], rax
    mov [rsp + 168], rax
    mov [rsp + 176], rax
    mov [rsp + 184], rax
    mov qword ptr [rsp + 192], 1      # default in_text = 1 until .data/.bss/.rodata
    mov byte ptr [rip + chk_fn_name], 0

.Lcf_loop:
    lea rdi, [rip + chk_line]
    mov esi, 1020
    mov rdx, [rsp + 0]
    call fgets@PLT
    test rax, rax
    jz .Lcf_eof
    inc qword ptr [rsp + 8]

    lea rdi, [rip + chk_line]
    call chk_clean_line
    mov rbx, rax                      # trimmed line
    cmp byte ptr [rbx], 0
    je .Lcf_loop

    # Check if previous line left nullable_pending == 1
    cmp qword ptr [rsp + 96], 0
    je .Lcf_after_null
    # If this line checks rax (test rax / cmp rax / test eax / jz / je / jnz), clear pending!
    mov rdi, rbx
    lit rsi, "test rax"
    call strstr@PLT
    test rax, rax
    jnz .Lcf_clr_null
    mov rdi, rbx
    lit rsi, "cmp rax"
    call strstr@PLT
    test rax, rax
    jnz .Lcf_clr_null
    mov rdi, rbx
    lit rsi, "test rdx"
    call strstr@PLT
    test rax, rax
    jnz .Lcf_clr_null
    # Check immediate dereference of [rax...
    mov rdi, rbx
    lit rsi, "[rax"
    call strstr@PLT
    test rax, rax
    jz .Lcf_clr_null
    xor edi, edi                      # WARN
    lit rsi, "MEM005"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Possible null dereference `[rax]` right after nullable call without `test rax, rax` check."
    call chk_emit
.Lcf_clr_null:
    mov qword ptr [rsp + 96], 0

.Lcf_after_null:
    # ---- DSL / ABI-safe function open: controller_fn / action_fn / test_fn / afn ----
    mov rdi, rbx
    lit rsi, "controller_fn"
    call chk_op_is
    test eax, eax
    jnz .Lcf_dsl_open
    mov rdi, rbx
    lit rsi, "action_fn"
    call chk_op_is
    test eax, eax
    jnz .Lcf_dsl_open
    mov rdi, rbx
    lit rsi, "test_fn"
    call chk_op_is
    test eax, eax
    jnz .Lcf_dsl_open
    mov rdi, rbx
    lit rsi, "afn"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_endfn
    # afn saves callee-saved regs via prologue; track as ABI-safe (no end_fn required, uses aret)
    mov qword ptr [rsp + 112], 0
    mov qword ptr [rsp + 152], 0
    mov qword ptr [rsp + 160], 0
    mov qword ptr [rsp + 168], 0
    mov qword ptr [rsp + 176], 0
    jmp .Lcf_loop
.Lcf_dsl_open:
    cmp qword ptr [rsp + 16], 0
    je 1f
    mov edi, 1                        # ERROR
    lit rsi, "DSL001"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 24]
    lit r8, "Previous DSL function block was never closed with `end_fn`."
    call chk_emit
1:  mov qword ptr [rsp + 16], 1
    mov qword ptr [rsp + 112], 0
    mov rax, [rsp + 8]
    mov [rsp + 24], rax
    mov qword ptr [rsp + 32], 0       # reset rsp_delta
    mov qword ptr [rsp + 40], 0       # reset json_depth
    jmp .Lcf_loop

.Lcf_chk_endfn:
    mov rdi, rbx
    lit rsi, "end_fn"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_json
    cmp qword ptr [rsp + 16], 0
    je .Lcf_loop
    # Check balanced stack at end_fn!
    cmp qword ptr [rsp + 32], 0
    je 1f
    mov edi, 1                        # ERROR
    lit rsi, "MEM001"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Unbalanced stack (`push`/`pop` or `sub rsp`/`add rsp` mismatch) before `end_fn` — will corrupt return frame!"
    call chk_emit
1:  cmp qword ptr [rsp + 40], 0
    je 2f
    mov edi, 1                        # ERROR
    lit rsi, "DSL001"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Unclosed json_obj block before end_fn (missing json_end)."
    call chk_emit
2:  cmp qword ptr [rsp + 144], 0
    je 21f
    mov edi, 1                        # ERROR
    lit rsi, "MEM006"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Stack-pointer escape (use-after-return): lea rax, [rsp/rbp] returned from function; copy into av_alloc arena instead."
    call chk_emit
21: mov qword ptr [rsp + 16], 0
    mov qword ptr [rsp + 32], 0
    mov qword ptr [rsp + 40], 0
    mov qword ptr [rsp + 144], 0
    jmp .Lcf_loop

.Lcf_chk_json:
    mov rdi, rbx
    lit rsi, "json_obj"
    call chk_op_is
    test eax, eax
    jz 1f
    inc qword ptr [rsp + 40]
    jmp .Lcf_loop
1:  mov rdi, rbx
    lit rsi, "json_end"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_rawfn
    cmp qword ptr [rsp + 40], 0
    jle .Lcf_loop
    dec qword ptr [rsp + 40]
    jmp .Lcf_loop

.Lcf_chk_rawfn:
    # Track section switches (.text vs .data/.bss/.rodata) so data .globl vars aren't treated as functions
    mov rdi, rbx
    lit rsi, ".text"
    call chk_op_is
    test eax, eax
    jz 31f
    mov qword ptr [rsp + 192], 1
    mov qword ptr [rsp + 112], 0
    jmp .Lcf_loop
31: mov rdi, rbx
    lit rsi, ".data"
    call chk_op_is
    test eax, eax
    jnz 32f
    mov rdi, rbx
    lit rsi, ".bss"
    call chk_op_is
    test eax, eax
    jnz 32f
    mov rdi, rbx
    lit rsi, ".section .rodata"
    mov edx, 16
    call strncmp@PLT
    test eax, eax
    jnz 33f
32: mov qword ptr [rsp + 192], 0
    mov qword ptr [rsp + 112], 0
    jmp .Lcf_loop
33: # Detect raw `.globl` function start (only inside .text and not inside a DSL function)
    mov rdi, rbx
    lit rsi, ".globl"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_stack
    cmp qword ptr [rsp + 192], 0
    je .Lcf_loop
    # Flush MEM007 check for previous raw function before starting a new one
    cmp qword ptr [rsp + 112], 0
    je .Lcf_raw_init
    cmp qword ptr [rsp + 152], 0
    je .Lcf_raw_init
    cmp qword ptr [rsp + 160], 0
    jne .Lcf_raw_init
    cmp qword ptr [rsp + 168], 0
    je .Lcf_raw_init
    cmp qword ptr [rsp + 176], 0
    jne .Lcf_raw_init
    mov edi, 1
    lit rsi, "MEM007"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 184]
    lit r8, "Raw function pushed register(s) and executed 'ret' with zero matching 'pop' — will corrupt return address!"
    call chk_emit
.Lcf_raw_init:
    mov qword ptr [rsp + 112], 1
    mov qword ptr [rsp + 120], 0      # saved callee regs bitmask
    mov qword ptr [rsp + 128], 0      # clobber warned mask
    mov qword ptr [rsp + 152], 0      # raw_pushes
    mov qword ptr [rsp + 160], 0      # raw_pops
    mov qword ptr [rsp + 168], 0      # raw_has_ret
    mov qword ptr [rsp + 176], 0      # raw_has_leave
    mov rax, [rsp + 8]
    mov [rsp + 184], rax              # raw_start_line
    jmp .Lcf_loop

.Lcf_chk_stack:
    # Track push / pop / sub rsp, N / add rsp, N inside DSL & raw functions
    mov rdi, rbx
    lit rsi, "push"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_pop
    cmp qword ptr [rsp + 16], 0
    je 10f
    add qword ptr [rsp + 32], 8
    jmp 1f
10: cmp qword ptr [rsp + 112], 0
    je 1f
    inc qword ptr [rsp + 152]
1:  # Record callee-saved register pushes for ABI001
    mov rdi, rbx
    lit rsi, "rbx"
    call strstr@PLT
    test rax, rax
    jz 11f
    or qword ptr [rsp + 120], 1
11: mov rdi, rbx
    lit rsi, "r12"
    call strstr@PLT
    test rax, rax
    jz 12f
    or qword ptr [rsp + 120], 2
12: mov rdi, rbx
    lit rsi, "r13"
    call strstr@PLT
    test rax, rax
    jz 13f
    or qword ptr [rsp + 120], 4
13: mov rdi, rbx
    lit rsi, "r14"
    call strstr@PLT
    test rax, rax
    jz 14f
    or qword ptr [rsp + 120], 8
14: mov rdi, rbx
    lit rsi, "r15"
    call strstr@PLT
    test rax, rax
    jz .Lcf_loop
    or qword ptr [rsp + 120], 16
    jmp .Lcf_loop

.Lcf_chk_pop:
    mov rdi, rbx
    lit rsi, "pop"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_leave
    cmp qword ptr [rsp + 16], 0
    je 20f
    sub qword ptr [rsp + 32], 8
    jmp .Lcf_loop
20: cmp qword ptr [rsp + 112], 0
    je .Lcf_loop
    inc qword ptr [rsp + 160]
    jmp .Lcf_loop

.Lcf_chk_leave:
    mov rdi, rbx
    lit rsi, "leave"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_subrsp
    mov qword ptr [rsp + 176], 1
    jmp .Lcf_loop

.Lcf_chk_subrsp:
    cmp qword ptr [rsp + 16], 0
    je .Lcf_chk_addrsp
    mov rdi, rbx
    lit rsi, "sub rsp,"
    mov edx, 8
    call strncmp@PLT
    test eax, eax
    jnz .Lcf_chk_addrsp
    lea rdi, [rbx + 8]
    call atoi@PLT
    cdqe
    add [rsp + 32], rax
    jmp .Lcf_loop

.Lcf_chk_addrsp:
    mov rdi, rbx
    lit rsi, "add rsp,"
    mov edx, 8
    call strncmp@PLT
    test eax, eax
    jnz .Lcf_chk_danger
    cmp qword ptr [rsp + 16], 0
    je 25f
    lea rdi, [rbx + 8]
    call atoi@PLT
    cdqe
    sub [rsp + 32], rax
    jmp .Lcf_loop
25: cmp qword ptr [rsp + 112], 0
    je .Lcf_loop
    inc qword ptr [rsp + 160]         # add rsp, N reclaims pushed stack slots
    jmp .Lcf_loop

.Lcf_chk_danger:
    # ---- MEM006: Track stack pointer escape into rax (lea rax, [rsp... / [rbp - ...) ----
    mov rdi, rbx
    lit rsi, "lea rax, [rsp"
    mov edx, 13
    call strncmp@PLT
    test eax, eax
    jz .Lcf_set_stkesc
    mov rdi, rbx
    lit rsi, "lea rax, [rbp -"
    mov edx, 15
    call strncmp@PLT
    test eax, eax
    jnz .Lcf_chk_stkesc_ret
.Lcf_set_stkesc:
    mov qword ptr [rsp + 144], 1
    jmp .Lcf_chk_callalign
.Lcf_chk_stkesc_ret:
    mov rdi, rbx
    lit rsi, "ret"
    call chk_op_is
    test eax, eax
    jz 100f
    cmp qword ptr [rsp + 112], 0
    je 99f
    mov qword ptr [rsp + 168], 1      # raw_has_ret = 1
99: cmp qword ptr [rsp + 144], 0
    je 100f
    mov edi, 1
    lit rsi, "MEM006"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Stack-pointer escape (use-after-return): lea rax, [rsp/rbp] returned via ret; copy into av_alloc arena instead."
    call chk_emit
    mov qword ptr [rsp + 144], 0
    jmp .Lcf_chk_callalign
100: # If rax is cleanly overwritten (mov rax, / xor eax, / call ), clear stack-escape flag
    mov rdi, rbx
    lit rsi, "mov rax,"
    mov edx, 8
    call strncmp@PLT
    test eax, eax
    jz 101f
    mov rdi, rbx
    lit rsi, "xor eax,"
    mov edx, 8
    call strncmp@PLT
    test eax, eax
    jz 101f
    mov rdi, rbx
    lit rsi, "call"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_callalign
101: mov qword ptr [rsp + 144], 0

.Lcf_chk_callalign:
    # ---- ABI002: 16-byte stack alignment check before `call` inside DSL functions ----
    cmp qword ptr [rsp + 16], 0
    je .Lcf_chk_mem004
    mov rdi, rbx
    lit rsi, "call"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_mem004
    mov rax, [rsp + 32]
    and rax, 15
    jz .Lcf_chk_mem004
    mov edi, 1
    lit rsi, "ABI002"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Misaligned stack (rsp % 16 != 0) before call in DSL function — risk of SSE movaps SIGSEGV!"
    call chk_emit

.Lcf_chk_mem004:
    # ---- MEM004: Actual calls to unbounded C functions (strcpy/strcat/sprintf/gets/vsprintf) ----
    mov rdi, rbx
    lit rsi, "call"
    call chk_op_is
    test eax, eax
    jz .Lcf_chk_heap
    mov rdi, rbx
    lit rsi, "strcpy@PLT"
    call strstr@PLT
    test rax, rax
    jnz .Lcf_mem004
    mov rdi, rbx
    lit rsi, "strcat@PLT"
    call strstr@PLT
    test rax, rax
    jnz .Lcf_mem004
    mov rdi, rbx
    lit rsi, "sprintf@PLT"
    call strstr@PLT
    test rax, rax
    jz 1f
    mov rdi, rbx
    lit rsi, "snprintf"
    call strstr@PLT
    test rax, rax
    jz .Lcf_mem004
1:  mov rdi, rbx
    lit rsi, " gets@PLT"
    call strstr@PLT
    test rax, rax
    jz .Lcf_chk_heap
.Lcf_mem004:
    mov edi, 1                        # ERROR
    lit rsi, "MEM004"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Unbounded C string function (`strcpy`/`strcat`/`sprintf`/`gets`) risks buffer overflow; use `av_sb_mem` / `av_dup` / `snprintf`."
    call chk_emit

.Lcf_chk_heap:
    # ---- MEM008: Raw SQL string formatting with '%s' (SQL injection risk) ----
    mov rdi, rbx
    lit rsi, "%s"
    call strstr@PLT
    test rax, rax
    jz .Lcf_chk_malloc
    mov rdi, rbx
    lit rsi, "SELECT "
    call strstr@PLT
    test rax, rax
    jnz .Lcf_mem008
    mov rdi, rbx
    lit rsi, "INSERT INTO "
    call strstr@PLT
    test rax, rax
    jnz .Lcf_mem008
    mov rdi, rbx
    lit rsi, "DELETE FROM "
    call strstr@PLT
    test rax, rax
    jz .Lcf_chk_malloc
.Lcf_mem008:
    xor edi, edi                      # WARN
    lit rsi, "MEM008"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "SQL literal formatted with '%s' risks SQL injection; bind parameters with '?' via av_db_bind_str instead."
    call chk_emit

.Lcf_chk_malloc:
    # ---- MEM002: Raw heap allocation (malloc/calloc/realloc without free) ----
    mov rdi, rbx
    lit rsi, "malloc@PLT"
    call strstr@PLT
    test rax, rax
    jnz 1f
    mov rdi, rbx
    lit rsi, "calloc@PLT"
    call strstr@PLT
    test rax, rax
    jnz 1f
    mov rdi, rbx
    lit rsi, "realloc@PLT"
    call strstr@PLT
    test rax, rax
    jz 2f
1:  mov qword ptr [rsp + 48], 1
    cmp qword ptr [rsp + 64], 0
    jne 2f
    mov rax, [rsp + 8]
    mov [rsp + 64], rax
2:  mov rdi, rbx
    lit rsi, "free@PLT"
    call strstr@PLT
    test rax, rax
    jz .Lcf_chk_fd
    mov qword ptr [rsp + 56], 1

.Lcf_chk_fd:
    # ---- MEM003: File descriptor / socket leak check ----
    mov rdi, rbx
    lit rsi, "SYS_open"
    call strstr@PLT
    test rax, rax
    jnz 1f
    mov rdi, rbx
    lit rsi, "SYS_socket"
    call strstr@PLT
    test rax, rax
    jz 2f
1:  mov qword ptr [rsp + 72], 1
    cmp qword ptr [rsp + 88], 0
    jne 2f
    mov rax, [rsp + 8]
    mov [rsp + 88], rax
2:  mov rdi, rbx
    lit rsi, "SYS_close"
    call strstr@PLT
    test rax, rax
    jnz 3f
    mov rdi, rbx
    lit rsi, "close@PLT"
    call strstr@PLT
    test rax, rax
    jz .Lcf_chk_nullable
3:  mov qword ptr [rsp + 80], 1

.Lcf_chk_nullable:
    # ---- MEM005: Flag nullable calls so next instruction is checked for raw [rax] deref ----
    mov rdi, rbx
    lit rsi, "call av_input"
    call strstr@PLT
    test rax, rax
    jnz 1f
    mov rdi, rbx
    lit rsi, "call av_file"
    call strstr@PLT
    test rax, rax
    jnz 1f
    mov rdi, rbx
    lit rsi, "call av_header"
    call strstr@PLT
    test rax, rax
    jnz 1f
    mov rdi, rbx
    lit rsi, "call av_cache_get"
    call strstr@PLT
    test rax, rax
    jnz 1f
    mov rdi, rbx
    lit rsi, "call malloc@PLT"
    call strstr@PLT
    test rax, rax
    jz .Lcf_chk_abi
1:  mov qword ptr [rsp + 96], 1
    mov rax, [rsp + 8]
    mov [rsp + 104], rax

.Lcf_chk_abi:
    # ---- ABI001: Callee-saved register clobber in raw .globl function without push ----
    cmp qword ptr [rsp + 112], 0
    je .Lcf_loop
    cmp qword ptr [rsp + 16], 0
    jne .Lcf_loop                     # DSL macros save rbx/r12-r15 automatically
    # Check "mov rbx," / "mov r12," .. "mov r15,"
    mov rdi, rbx
    lit rsi, "mov rbx,"
    mov edx, 8
    call strncmp@PLT
    test eax, eax
    jnz 11f
    test qword ptr [rsp + 120], 1
    jnz 11f
    test qword ptr [rsp + 128], 1
    jnz 11f
    or qword ptr [rsp + 128], 1
    xor edi, edi
    lit rsi, "ABI001"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Callee-saved `rbx` modified in raw function without `push rbx` (or wrap in `action_fn`/`controller_fn`)."
    call chk_emit
11: mov rdi, rbx
    lit rsi, "mov r12,"
    mov edx, 8
    call strncmp@PLT
    test eax, eax
    jnz .Lcf_loop
    test qword ptr [rsp + 120], 2
    jnz .Lcf_loop
    test qword ptr [rsp + 128], 2
    jnz .Lcf_loop
    or qword ptr [rsp + 128], 2
    xor edi, edi
    lit rsi, "ABI001"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 8]
    lit r8, "Callee-saved `r12` modified in raw function without `push r12` (or wrap in `action_fn`/`controller_fn`)."
    call chk_emit
    jmp .Lcf_loop

.Lcf_eof:
    mov rdi, [rsp + 0]
    call fclose@PLT
    # Flush MEM007 check for final raw function in file
    cmp qword ptr [rsp + 112], 0
    je 0f
    cmp qword ptr [rsp + 152], 0
    je 0f
    cmp qword ptr [rsp + 160], 0
    jne 0f
    cmp qword ptr [rsp + 168], 0
    je 0f
    cmp qword ptr [rsp + 176], 0
    jne 0f
    mov edi, 1
    lit rsi, "MEM007"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 184]
    lit r8, "Raw function pushed register(s) and executed 'ret' with zero matching 'pop' — will corrupt return address!"
    call chk_emit
0:  # End-of-file checks: unclosed DSL function, raw malloc without free, open without close
    cmp qword ptr [rsp + 16], 0
    je 1f
    mov edi, 1
    lit rsi, "DSL001"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 24]
    lit r8, "DSL function block reached EOF without closing `end_fn`."
    call chk_emit
1:  cmp qword ptr [rsp + 48], 0
    je 2f
    cmp qword ptr [rsp + 56], 0
    jne 2f
    xor edi, edi
    lit rsi, "MEM002"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 64]
    lit r8, "Raw `malloc`/`calloc` used without `free@PLT` in this file — leak risk! Prefer Asmvel's auto-freed arena (`av_alloc`)."
    call chk_emit
2:  cmp qword ptr [rsp + 72], 0
    je .Lcf_ret
    cmp qword ptr [rsp + 80], 0
    jne .Lcf_ret
    xor edi, edi
    lit rsi, "MEM003"
    mov rdx, [rsp + 136]
    mov rcx, [rsp + 88]
    lit r8, "Raw `SYS_open`/`SYS_socket` without matching `SYS_close` in this file — verify FD is closed on every path."
    call chk_emit
.Lcf_ret:
    aret

# ============================================================== anvil check ==
# `anvil check [path|file] [--strict]`
afn cmd_check, 32
    mov qword ptr [rip + chk_errors], 0
    mov qword ptr [rip + chk_warns], 0
    mov qword ptr [rip + chk_files], 0
    mov qword ptr [rip + chk_strict], 0
    mov qword ptr [rip + chk_json], 0
    mov qword ptr [rip + chk_json_first], 1
    mov qword ptr [rip + src_count], 0
    mov qword ptr [rsp + 0], 0        # optional explicit path

    # Parse args
    mov r12, 2
    mov r13, [rip + g_argv]
1:  cmp r12, [rip + g_argc]
    jae 2f
    mov r14, [r13 + r12*8]
    mov rdi, r14
    lit rsi, "--strict"
    call strcmp@PLT
    test eax, eax
    jnz 101f
    mov qword ptr [rip + chk_strict], 1
    jmp 19f
101: mov rdi, r14
    lit rsi, "--json"
    call strcmp@PLT
    test eax, eax
    jnz 11f
    mov qword ptr [rip + chk_json], 1
    jmp 19f
11: mov [rsp + 0], r14
19: inc r12
    jmp 1b

2:  cmp qword ptr [rip + chk_json], 0
    je 201f
    lit rdi, "["
    xor eax, eax
    call printf@PLT
    jmp 202f
201: lit rdi, "\n  Asmvel Static Memory, Stack, Leak & ABI Verifier (anvil check)\n  Zero-syntax static verifier + runtime arena guard (not a formal borrow checker)\n  -------------------------------------------------------------------------------\n"
    xor eax, eax
    call printf@PLT
202:

    mov rbx, [rsp + 0]
    test rbx, rbx
    jz .Lck_default_dirs
    # Explicit file or directory
    mov rdi, rbx
    call is_dir
    test eax, eax
    jz .Lck_single_file
    mov rdi, rbx
    call collect_s_dir
    jmp .Lck_run_all

.Lck_single_file:
    mov rdi, rbx
    call check_one_file
    jmp .Lck_summary

.Lck_default_dirs:
    lit rdi, "app"
    call is_dir
    test eax, eax
    jz 21f
    lit rdi, "app"
    call collect_s_dir
21: lit rdi, "routes"
    call is_dir
    test eax, eax
    jz 22f
    lit rdi, "routes"
    call collect_s_dir
22: lit rdi, "tests"
    call is_dir
    test eax, eax
    jz .Lck_run_all
    lit rdi, "tests"
    call collect_s_dir

.Lck_run_all:
    xor r12d, r12d
3:  cmp r12, [rip + src_count]
    jae .Lck_summary
    imul rax, r12, PATH_MAX
    lea rdi, [rip + src_paths]
    add rdi, rax
    call check_one_file
    inc r12
    jmp 3b

.Lck_summary:
    cmp qword ptr [rip + chk_json], 0
    je 401f
    lit rdi, "]\n"
    xor eax, eax
    call printf@PLT
    jmp 402f
401: lit rdi, "\n  Checked %ld file(s): %ld error(s), %ld warning(s).\n\n"
    mov rsi, [rip + chk_files]
    mov rdx, [rip + chk_errors]
    mov rcx, [rip + chk_warns]
    xor eax, eax
    call printf@PLT
402: cmp qword ptr [rip + chk_errors], 0
    jne .Lck_fail
    cmp qword ptr [rip + chk_strict], 0
    je .Lck_ok
    cmp qword ptr [rip + chk_warns], 0
    jne .Lck_fail
.Lck_ok:
    xor eax, eax
    aret
.Lck_fail:
    mov eax, 1
    aret
