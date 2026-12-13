# ============================================================================
#  view.s - a Blade-flavoured template engine
#
#   {{ name }}  escaped        {!! name !!}  raw
#   @if(name) / @if(!name) ... @else ... @endif
#   @foreach(collection) ... {{ column }} ... @endforeach
#   @extends('layouts.app')  @section('title', 'Text')  @section('content') ... @endsection
#   @yield('content')  @include('partials.nav')  @csrf  @method('DELETE')
#   Special names: env.KEY, session.KEY, auth.id, csrf_token, row.column
# ============================================================================
.include "asmvel.inc"

.equ MAX_VARS, 64
.equ MAX_COLLS, 16
.equ MAX_ROWS, 8
.equ MAX_SECTIONS, 16

.bss
.balign 16
vars:      .skip MAX_VARS * 32
colls:     .skip MAX_COLLS * 32
rows:      .skip MAX_ROWS * 8
sections:  .skip MAX_SECTIONS * 32

.data
.balign 8
var_n:     .quad 0
coll_n:    .quad 0
row_n:     .quad 0
section_n: .quad 0

.text
# ------------------------------------------------------------ public API --
# av_view_with(rdi = key C string, rsi = value p, rdx = value len)
.globl av_view_with
av_view_with:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_strlen
    mov r14, rax
    xor r15d, r15d
1:  cmp r15, [rip + var_n]
    jae 2f
    mov rax, r15
    shl rax, 5
    lea rcx, [rip + vars]
    add rcx, rax
    mov rdi, [rcx]
    mov rsi, [rcx + 8]
    mov rdx, rbx
    mov rcx, r14
    call av_streq
    test eax, eax
    jnz 3f
    inc r15
    jmp 1b
2:  cmp r15, MAX_VARS
    jae 9f
    inc qword ptr [rip + var_n]
3:  mov rax, r15
    shl rax, 5
    lea rcx, [rip + vars]
    add rcx, rax
    mov [rcx], rbx
    mov [rcx + 8], r14
    mov [rcx + 16], r12
    mov [rcx + 24], r13
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_view_collection(rdi = name, rsi = SQL, rdx = bind p (0 = none), rcx = bind len)
.globl av_view_collection
av_view_collection:
    mov rax, [rip + coll_n]
    cmp rax, MAX_COLLS
    jae 1f
    mov r8, rax
    shl r8, 5
    lea r9, [rip + colls]
    add r9, r8
    mov [r9], rdi
    mov [r9 + 8], rsi
    mov [r9 + 16], rdx
    mov [r9 + 24], rcx
    inc rax
    mov [rip + coll_n], rax
1:  ret

# render view rdi (e.g. "auth.login") into the response; panics if missing
.globl av_view
av_view:
    push rbx
    mov rbx, rdi
    call av_view_try
    test eax, eax
    jnz 1f
    call av_sb_reset
    cstr rdi, "view not found: "
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    jmp av_panic
1:  pop rbx
    ret

# rax = 1 if view rdi existed and was rendered
.globl av_view_try
av_view_try:
    push rbx
    call load_view
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call render_top
    mov eax, 1
9:  pop rbx
    ret

# (rax,rdx) = contents of resources/views/<name>.html  (dots become slashes)
load_view:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    call av_sb_reset
    cstr rdi, "resources/views/"
    call av_sb_cstr
1:  movzx edi, byte ptr [rbx]
    test dil, dil
    jz 2f
    cmp dil, '.'
    jne 11f
    mov dil, '/'
11: call av_sb_char
    inc rbx
    jmp 1b
2:  cstr rdi, ".html"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_read_file
    pop r13
    pop r12
    pop rbx
    ret

# same, from a (p,len) name
load_view_n:
    push rbx
    call av_dup
    mov rdi, rax
    call load_view
    pop rbx
    ret

# ------------------------------------------------------------- helpers ----
# rax = 1 if (rdi .. rsi end) starts with C string rdx
at_kw:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    sub r12, rdi
    mov rdi, rbx
    mov rsi, r12
    call av_starts_with
    pop r13
    pop r12
    pop rbx
    ret

# Parse "(args)" at rdi (pointing just after '('), end rsi.
# rax = args p, rdx = args len (trimmed, quotes stripped), rcx = pointer after ')'
parse_args:
    mov r8, rsi
    mov rcx, rdi
1:  cmp rcx, r8
    jae 2f
    cmp byte ptr [rcx], ')'
    je 2f
    inc rcx
    jmp 1b
2:  push rcx
    push r8
    mov rsi, rcx
    sub rsi, rdi
    call av_trim
    call unquote
    pop r8
    pop rcx
    cmp rcx, r8
    jae 3f
    inc rcx
3:  ret

# strip one level of '...' or "..." from (rax,rdx)
unquote:
    cmp rdx, 2
    jb 1f
    movzx ecx, byte ptr [rax]
    cmp cl, 39
    je 2f
    cmp cl, '"'
    jne 1f
2:  cmp cl, [rax + rdx - 1]
    jne 1f
    # only when the quote does not occur inside ('a', 'b' is two arguments)
    mov r9, 1
3:  lea r10, [rdx - 1]
    cmp r9, r10
    jae 4f
    cmp cl, [rax + r9]
    je 1f
    inc r9
    jmp 3b
4:  inc rax
    sub rdx, 2
1:  ret

# find_block(rdi = start, rsi = end, rdx = open kw, rcx = close kw, r8 = else kw|0)
# rax = position of the closing keyword (or end), rdx = else position or 0
find_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    xor ebp, ebp                      # depth
    mov qword ptr [rsp], 0            # else pos
1:  cmp rbx, r12
    jae 8f
    cmp byte ptr [rbx], '@'
    jne 7f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call at_kw
    test eax, eax
    jz 2f
    inc rbp
    jmp 7f
2:  mov rdi, rbx
    mov rsi, r12
    mov rdx, r14
    call at_kw
    test eax, eax
    jz 3f
    test rbp, rbp
    jz 9f
    dec rbp
    jmp 7f
3:  test r15, r15
    jz 7f
    test rbp, rbp
    jnz 7f
    cmp qword ptr [rsp], 0
    jne 7f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r15
    call at_kw
    test eax, eax
    jz 7f
    mov [rsp], rbx
7:  inc rbx
    jmp 1b
8:  mov rbx, r12
9:  mov rax, rbx
    mov rdx, [rsp]
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------- lookups ----
# rax = collection entry for (rdi,rsi) or 0
find_collection:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
    lea r14, [rip + colls]
1:  cmp rbx, [rip + coll_n]
    jae 8f
    mov rdi, r12
    mov rsi, r13
    mov rdx, [r14]
    call av_streq_cstr
    test eax, eax
    jnz 2f
    inc rbx
    add r14, 32
    jmp 1b
2:  mov rax, r14
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = prepared stmt for collection entry rdi
coll_prepare:
    sub rsp, 24
    mov rax, [rdi + 16]
    mov rcx, [rdi + 24]
    mov [rsp], rax
    mov [rsp + 8], rcx
    mov rdi, [rdi + 8]
    mov rsi, rsp
    xor edx, edx
    test rax, rax
    jz 1f
    mov edx, 1
1:  call av_db_prepare
    add rsp, 24
    ret

# lookup(rdi = name p, rsi = name len) -> rax p, rdx len, rcx = found
lookup:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    # env.KEY
    cstr rdx, "env."
    call av_starts_with
    test eax, eax
    jz 1f
    lea rdi, [rbx + 4]
    lea rsi, [r12 - 4]
    call av_dup
    mov rdi, rax
    call av_env
    jmp .Lfound_if_ptr
1:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "session."
    call av_starts_with
    test eax, eax
    jz 2f
    lea rdi, [rbx + 8]
    lea rsi, [r12 - 8]
    call av_dup
    mov rdi, rax
    call av_session_get
    jmp .Lfound_if_ptr
2:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "auth.id"
    call av_streq_cstr
    test eax, eax
    jz 3f
    call av_auth_id
    jmp .Lfound_if_ptr
3:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "csrf_token"
    call av_streq_cstr
    test eax, eax
    jz 4f
    call av_csrf_token
    jmp .Lfound_if_ptr
4:  # dotted names: use the part after the last '.'
    lea rcx, [rbx + r12]
41: cmp rcx, rbx
    je 42f
    cmp byte ptr [rcx - 1], '.'
    je 43f
    dec rcx
    jmp 41b
43: mov rax, rbx
    add rax, r12
    sub rax, rcx
    mov rbx, rcx
    mov r12, rax
42: # current rows, innermost first
    mov r13, [rip + row_n]
5:  test r13, r13
    jz 6f
    dec r13
    lea rax, [rip + rows]
    mov r14, [rax + r13*8]            # stmt
    mov rdi, r14
    call sqlite3_column_count@PLT
    mov r15d, eax
51: test r15d, r15d
    jz 5b
    dec r15d
    mov rdi, r14
    mov esi, r15d
    call sqlite3_column_name@PLT
    mov rdx, rax
    mov rdi, rbx
    mov rsi, r12
    call av_streq_cstr
    test eax, eax
    jz 51b
    mov rdi, r14
    mov esi, r15d
    call sqlite3_column_text@PLT
    test rax, rax
    jz .Lempty_found
    push rax
    sub rsp, 8
    mov rdi, r14
    mov esi, r15d
    call sqlite3_column_bytes@PLT
    movsxd rdx, eax
    add rsp, 8
    pop rax
    mov ecx, 1
    jmp 9f
6:  # view variables
    xor r13d, r13d
    lea r14, [rip + vars]
61: cmp r13, [rip + var_n]
    jae .Lnotfound
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov rdx, rbx
    mov rcx, r12
    call av_streq
    test eax, eax
    jnz 62f
    inc r13
    add r14, 32
    jmp 61b
62: mov rax, [r14 + 16]
    mov rdx, [r14 + 24]
    mov ecx, 1
    jmp 9f
.Lfound_if_ptr:
    xor ecx, ecx
    test rax, rax
    setnz cl
    jmp 9f
.Lempty_found:
    xor edx, edx
    mov ecx, 1
    jmp 9f
.Lnotfound:
    xor eax, eax
    xor edx, edx
    xor ecx, ecx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if name (rdi,rsi) is truthy: a non-empty value other than "0",
# or a collection with at least one row
truthy:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    call lookup
    test ecx, ecx
    jz 3f
    test rdx, rdx
    jz 8f
    cmp rdx, 1
    jne 1f
    cmp byte ptr [rax], '0'
    je 8f
1:  mov eax, 1
    jmp 9f
3:  mov rdi, rbx
    mov rsi, r12
    call find_collection
    test rax, rax
    jz 8f
    mov rdi, rax
    call coll_prepare
    mov r13, rax
    mov rdi, rax
    call sqlite3_step@PLT
    mov ebx, eax
    mov rdi, r13
    call sqlite3_finalize@PLT
    xor eax, eax
    cmp ebx, SQLITE_ROW
    sete al
    jmp 9f
8:  xor eax, eax
9:  pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------ sections ----
section_add:    # rdi,rsi = name; rdx,rcx = body  (first definition wins)
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call section_find
    test rax, rax
    jnz 9f
    mov rax, [rip + section_n]
    cmp rax, MAX_SECTIONS
    jae 9f
    shl rax, 5
    lea rcx, [rip + sections]
    add rcx, rax
    mov [rcx], rbx
    mov [rcx + 8], r12
    mov [rcx + 16], r13
    mov [rcx + 24], r14
    inc qword ptr [rip + section_n]
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section_find:   # rax = entry for (rdi,rsi) or 0
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
    lea r14, [rip + sections]
1:  cmp rbx, [rip + section_n]
    jae 8f
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov rdx, r12
    mov rcx, r13
    call av_streq
    test eax, eax
    jnz 2f
    inc rbx
    add r14, 32
    jmp 1b
2:  mov rax, r14
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# collect @section blocks in (rdi .. rsi)
collect_sections:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
1:  cmp rbx, r12
    jae 9f
    cmp byte ptr [rbx], '@'
    jne 8f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@section("
    call at_kw
    test eax, eax
    jz 8f
    lea rdi, [rbx + 9]
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    mov r13, rax                      # args
    mov r14, rdx
    # inline form: @section('title', 'Value')
    xor ecx, ecx
2:  cmp rcx, r14
    jae 3f
    cmp byte ptr [r13 + rcx], ','
    je 4f
    inc rcx
    jmp 2b
4:  mov [rsp], rcx
    mov rdi, r13
    mov rsi, rcx
    call av_trim
    call unquote
    mov r15, rax
    mov [rsp + 8], rdx
    mov rcx, [rsp]
    lea rdi, [r13 + rcx + 1]
    mov rsi, r14
    sub rsi, rcx
    dec rsi
    call av_trim
    call unquote
    mov rcx, rdx
    mov rdx, rax
    mov rdi, r15
    mov rsi, [rsp + 8]
    call section_add
    jmp 1b
3:  # block form
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    strlit rdx, rcx, "@endsection"
    call av_find
    test rax, rax
    js 9f
    mov r15, rax
    mov rdi, r13
    mov rsi, r14
    mov rdx, rbx
    mov rcx, r15
    call section_add
    lea rbx, [rbx + r15 + 11]
    jmp 1b
8:  inc rbx
    jmp 1b
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------- rendering --
# render a whole view, handling @extends
render_top:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    lea r12, [rdi + rsi]
    call av_trim
    mov rdi, rax
    lea rsi, [rax + rdx]
    cstr rdx, "@extends("
    call at_kw
    test eax, eax
    jz 5f
    mov rdi, rbx
    mov rsi, r12
    call collect_sections
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    call av_trim
    lea rdi, [rax + 9]
    mov rsi, r12
    call parse_args
    mov rdi, rax
    mov rsi, rdx
    call load_view_n
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call render_top
    jmp 9f
5:  mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    call render
9:  pop r13
    pop r12
    pop rbx
    ret

# render(rdi = template, rsi = len)
render:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40
    mov rbx, rdi
    lea r12, [rdi + rsi]
.Lr_loop:
    cmp rbx, r12
    jae .Lr_done
    movzx eax, byte ptr [rbx]
    cmp al, '{'
    je .Lr_brace
    cmp al, '@'
    je .Lr_at
.Lr_text:
    # copy a run of plain text
    lea r13, [rbx + 1]
1:  cmp r13, r12
    jae 2f
    movzx eax, byte ptr [r13]
    cmp al, '{'
    je 2f
    cmp al, '@'
    je 2f
    inc r13
    jmp 1b
2:  mov rdi, rbx
    mov rsi, r13
    sub rsi, rbx
    call av_out
    mov rbx, r13
    jmp .Lr_loop

.Lr_brace:
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "{{"
    call at_kw
    test eax, eax
    jnz .Lr_echo
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "{!!"
    call at_kw
    test eax, eax
    jnz .Lr_raw
    jmp .Lr_text
.Lr_echo:
    lea rdi, [rbx + 2]
    mov rsi, r12
    sub rsi, rdi
    strlit rdx, rcx, "}}"
    call av_find
    test rax, rax
    js .Lr_text
    mov r13, rax
    lea rdi, [rbx + 2]
    mov rsi, r13
    call echo_name
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
    lea rbx, [rbx + r13 + 4]
    jmp .Lr_loop
.Lr_raw:
    lea rdi, [rbx + 3]
    mov rsi, r12
    sub rsi, rdi
    strlit rdx, rcx, "!!}"
    call av_find
    test rax, rax
    js .Lr_text
    mov r13, rax
    lea rdi, [rbx + 3]
    mov rsi, r13
    call echo_name
    mov rdi, rax
    mov rsi, rdx
    call av_out
    lea rbx, [rbx + r13 + 6]
    jmp .Lr_loop

.Lr_at:
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@@"
    call at_kw
    test eax, eax
    jz 1f
    mov dil, '@'
    call av_out_char
    add rbx, 2
    jmp .Lr_loop
1:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@foreach("
    call at_kw
    test eax, eax
    jnz .Lr_foreach
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@if("
    call at_kw
    test eax, eax
    jnz .Lr_if
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@yield("
    call at_kw
    test eax, eax
    jnz .Lr_yield
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@section("
    call at_kw
    test eax, eax
    jnz .Lr_section
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@extends("
    call at_kw
    test eax, eax
    jnz .Lr_skipargs9
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@include("
    call at_kw
    test eax, eax
    jnz .Lr_include
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@csrf"
    call at_kw
    test eax, eax
    jnz .Lr_csrf
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@method("
    call at_kw
    test eax, eax
    jnz .Lr_method
    jmp .Lr_text

.Lr_skipargs9:
    lea rdi, [rbx + 9]
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    jmp .Lr_loop

.Lr_if:
    lea rdi, [rbx + 4]
    mov rsi, r12
    call parse_args
    mov rbx, rcx                      # body start
    mov r13, rax                      # cond p
    mov r14, rdx                      # cond len
    xor ebp, ebp                      # negate
    test r14, r14
    jz 1f
    cmp byte ptr [r13], '!'
    jne 1f
    mov ebp, 1
    inc r13
    dec r14
1:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@if("
    cstr rcx, "@endif"
    cstr r8, "@else"
    call find_block
    mov r15, rax                      # @endif
    mov [rsp], rdx                    # @else or 0
    mov rdi, r13
    mov rsi, r14
    call truthy
    xor eax, ebp
    test eax, eax
    jz 3f
    mov rdi, rbx                      # true branch
    mov rsi, [rsp]
    test rsi, rsi
    jnz 2f
    mov rsi, r15
2:  sub rsi, rbx
    call render
    jmp 4f
3:  mov rdi, [rsp]                    # false branch
    test rdi, rdi
    jz 4f
    add rdi, 5
    mov rsi, r15
    sub rsi, rdi
    call render
4:  lea rbx, [r15 + 6]
    cmp rbx, r12
    jbe .Lr_loop
    mov rbx, r12
    jmp .Lr_loop

.Lr_foreach:
    lea rdi, [rbx + 9]
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    mov r13, rax
    mov r14, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "@foreach("
    cstr rcx, "@endforeach"
    xor r8d, r8d
    call find_block
    mov r15, rax
    mov rdi, r13
    mov rsi, r14
    call find_collection
    test rax, rax
    jz 4f
    mov rdi, rax
    call coll_prepare
    mov [rsp], rax                    # stmt
    mov rcx, [rip + row_n]
    cmp rcx, MAX_ROWS
    jae 3f
    lea rdx, [rip + rows]
    mov [rdx + rcx*8], rax
    inc rcx
    mov [rip + row_n], rcx
1:  mov rdi, [rsp]
    call sqlite3_step@PLT
    cmp eax, SQLITE_ROW
    jne 2f
    mov rdi, rbx
    mov rsi, r15
    sub rsi, rbx
    call render
    jmp 1b
2:  dec qword ptr [rip + row_n]
3:  mov rdi, [rsp]
    call sqlite3_finalize@PLT
4:  lea rbx, [r15 + 11]
    cmp rbx, r12
    jbe .Lr_loop
    mov rbx, r12
    jmp .Lr_loop

.Lr_yield:
    lea rdi, [rbx + 7]
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call section_find
    test rax, rax
    jz .Lr_loop
    mov rdi, [rax + 16]
    mov rsi, [rax + 24]
    call render
    jmp .Lr_loop

.Lr_section:
    # sections were collected by render_top; skip the block here
    lea rdi, [rbx + 9]
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    xor ecx, ecx
1:  cmp rcx, rdx
    jae 2f
    cmp byte ptr [rax + rcx], ','
    je .Lr_loop                       # inline form, nothing more to skip
    inc rcx
    jmp 1b
2:  mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    strlit rdx, rcx, "@endsection"
    call av_find
    test rax, rax
    js .Lr_done
    lea rbx, [rbx + rax + 11]
    jmp .Lr_loop

.Lr_include:
    lea rdi, [rbx + 9]
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call load_view_n
    test rax, rax
    jz .Lr_loop
    mov rdi, rax
    mov rsi, rdx
    call render
    jmp .Lr_loop

.Lr_csrf:
    add rbx, 5
    cstr rdi, "<input type=\"hidden\" name=\"_token\" value=\""
    call av_out_cstr
    call av_csrf_token
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
    cstr rdi, "\">"
    call av_out_cstr
    jmp .Lr_loop

.Lr_method:
    lea rdi, [rbx + 8]
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    mov r13, rax
    mov r14, rdx
    cstr rdi, "<input type=\"hidden\" name=\"_method\" value=\""
    call av_out_cstr
    mov rdi, r13
    mov rsi, r14
    call av_out_html
    cstr rdi, "\">"
    call av_out_cstr
    jmp .Lr_loop

.Lr_done:
    add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# value for the expression between braces at (rdi, len rsi): trims and drops '$'
echo_name:
    sub rsp, 8
    call av_trim
    test rdx, rdx
    jz 1f
    cmp byte ptr [rax], '$'
    jne 1f
    inc rax
    dec rdx
1:  mov rdi, rax
    mov rsi, rdx
    call lookup
    add rsp, 8
    ret
