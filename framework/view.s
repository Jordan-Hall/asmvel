# ============================================================================
#  view.s - a Blade-flavoured template engine
#
#  Echo:      {{ expr }} (escaped)   {!! expr !!} (raw)   {{-- comment --}}
#             @{{ literal }}  @@ (a literal @)
#  Blocks:    @if(expr) @elseif(expr) @else @endif     @unless(expr) @endunless
#             @isset(expr) @endisset   @empty(expr) @endempty
#             @auth @endauth   @guest @endguest   @can('gate', arg) @endcan
#             @cannot(...) @endcannot   @error('field') {{ $message }} @enderror
#             @foreach($posts as $post) ... @endforeach
#             @forelse($posts as $post) ... @empty ... @endforelse
#  Layouts:   @extends('layouts.app') @section('title', 'Text')
#             @section('content') ... @endsection   @yield('content', 'default')
#             @include('partials.nav')
#  Forms:     @csrf  @method('DELETE')  @checked(expr) @selected(expr)
#             @disabled(expr) @readonly(expr) @required(expr)
#  Other:     @lang('key')  @json(expr)
#
#  Expressions: literals ('text', "text", 12, true, false, null), names
#  ($user_name, $post->title, row columns, loop.index), ! && || ?? and
#  == != === !== < > <= >= with parentheses, plus the helpers
#  old('f', 'default')  __('text')  route('name', arg...)  url('/p')
#  asset('css/app.css')  session('k')  env('K')  csrf_token()
#  $errors->has('f') / ->first('f') / ->any()  can('gate', arg)
#  strtoupper() strtolower() ucfirst()
#  Special names: env.KEY, session.KEY, old.FIELD, errors.FIELD, errors.any,
#  auth.id, auth.check, auth.user.COLUMN, csrf_token, app.locale,
#  $loop->index / iteration / first / last / count / remaining / even / odd / depth
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_compiled_views
.weak __stop_asmvel_compiled_views

.equ MAX_VARS, 64
.equ MAX_COLLS, 16
.equ MAX_LOOPS, 8
.equ MAX_SECTIONS, 32
.equ MAX_SEPS, 32
.equ SEP_ELSEIF, 1
.equ SEP_ELSE, 2
.equ SEP_EMPTY, 3

.bss
.balign 16
vars:      .skip MAX_VARS * 32     # name p,l / value p,l
colls:     .skip MAX_COLLS * 32    # name cstr, sql cstr, bind p,l
loops:     .skip MAX_LOOPS * 32    # stmt, collection, iteration, count (-1 = unknown)
sections:  .skip MAX_SECTIONS * 48   # name p,l / body p,l / literal flag
seps:      .skip MAX_SEPS * 16     # position, kind (from the last scan_block)
nbuf:      .skip 128
var_n:     .skip 8
coll_n:    .skip 8
loop_n:    .skip 8
section_n: .skip 8
sep_n:     .skip 8
xp:        .skip 8                 # expression cursor
xe:        .skip 8                 # expression end

.section .rodata
one_str:   .ascii "1"
empty_str: .byte 0

.text

on_request_reset view_reset
view_reset:
    xor eax, eax
    mov [rip + var_n], rax
    mov [rip + coll_n], rax
    mov [rip + loop_n], rax
    mov [rip + section_n], rax
    ret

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

# av_view_collection_binds(rdi = name, rsi = SQL, rdx = binds {p,l}[], rcx = count)
.globl av_view_collection_binds
av_view_collection_binds:
    test rcx, rcx
    jnz 1f
    xor edx, edx             # no binds
1:  neg rcx
    jmp av_view_collection

# render view rdi (e.g. "auth.login") into the response; panics if missing
.globl av_view
av_view:
    push rbx
    mov rbx, rdi
    call av_view_try
    test eax, eax
    jnz 1f
    call av_sb_reset
    cstr rdi, "View ["
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    cstr rdi, "] not found."
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    jmp av_panic
1:  pop rbx
    ret

# rax = compiled view fn for name rdi (dots or slashes), or 0
find_compiled_view:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    # normalize '/' -> '.' into sb so both "auth/login" and "auth.login" match
    call av_sb_reset
    mov rcx, r12
1:  movzx edi, byte ptr [rcx]
    test dil, dil
    jz 2f
    cmp dil, '/'
    jne 11f
    mov dil, '.'
11: push rcx
    sub rsp, 8
    call av_sb_char
    add rsp, 8
    pop rcx
    inc rcx
    jmp 1b
2:  call av_sb_finish
    mov r13, rax
    mov r14, rdx
    mov rbx, [rip + __start_asmvel_compiled_views@GOTPCREL]
    test rbx, rbx
    jz 8f
3:  mov rax, [rip + __stop_asmvel_compiled_views@GOTPCREL]
    cmp rbx, rax
    jae 8f
    mov rdi, r13
    mov rsi, r14
    mov rdx, [rbx]
    call av_streq_cstr
    test eax, eax
    jnz 4f
    add rbx, 16
    jmp 3b
4:  mov rax, [rbx + 8]
    jmp 9f
8:  xor eax, eax
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = number of AOT-compiled views linked into the binary
.globl av_compiled_view_count
av_compiled_view_count:
    mov rax, [rip + __start_asmvel_compiled_views@GOTPCREL]
    test rax, rax
    jz 1f
    mov rcx, [rip + __stop_asmvel_compiled_views@GOTPCREL]
    sub rcx, rax
    mov rax, rcx
    shr rax, 4
    ret
1:  xor eax, eax
    ret

# rax = 1 if view rdi existed and was rendered
.globl av_view_try
av_view_try:
    push rbx
    mov rbx, rdi
    # check compiled views unless VIEW_CACHE=false|0
    cstr rdi, "VIEW_CACHE"
    call av_env
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "false"
    call av_streq_cstr
    test eax, eax
    jnz 2f
    cstr rdi, "VIEW_CACHE"
    call av_env
    cmp rdx, 1
    jne 1f
    cmp byte ptr [rax], '0'
    je 2f
1:  mov rdi, rbx
    call find_compiled_view
    test rax, rax
    jz 2f
    call rax
    mov eax, 1
    jmp 9f
2:  mov rdi, rbx
    call load_view
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call render_top
    mov eax, 1
9:  pop rbx
    ret

# (rax,rdx) = view rdi rendered to a string (view()->render()), e.g. for mail
.globl av_render
av_render:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, [rip + av_out_len]
    mov r13, [rip + section_n]
    mov qword ptr [rip + section_n], 0
    mov rdi, rbx
    call av_view
    lea rdi, [rip + av_out_buf]
    add rdi, r12
    mov rsi, [rip + av_out_len]
    sub rsi, r12
    call av_dup
    mov [rip + av_out_len], r12
    mov [rip + section_n], r13
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = contents of resources/views/<name>.html  (dots become slashes)
load_view:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    cmp byte ptr [rbx], 0
    je 8f
    cmp byte ptr [rbx], '/'
    je 8f
    cmp byte ptr [rbx], '.'
    je 8f
    call av_sb_reset
    cstr rdi, "resources/views/"
    call av_sb_cstr
1:  movzx edi, byte ptr [rbx]
    test dil, dil
    jz 2f
    cmp dil, '\\'                     # reject backslashes
    je 8f
    cmp dil, '.'
    jne 11f
    cmp byte ptr [rbx + 1], '.'       # reject ".."
    je 8f
    mov dil, '/'
11: cmp dil, '/'                      # reject "/." or "//"
    jne 12f
    cmp byte ptr [rbx + 1], '.'
    je 8f
    cmp byte ptr [rbx + 1], '/'
    je 8f
12: call av_sb_char
    inc rbx
    jmp 1b
2:  cstr rdi, ".html"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_read_file
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r13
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

# rax = 1 if byte dil is [A-Za-z0-9_]   (clobbers only eax, edx)
is_word:
    movzx eax, dil
    cmp eax, '_'
    je 1f
    lea edx, [rax - '0']
    cmp edx, 9
    jbe 1f
    or eax, 0x20
    sub eax, 'a'
    cmp eax, 25
    jbe 1f
    xor eax, eax
    ret
1:  mov eax, 1
    ret

# kw_at(rdi = pos, rsi = end, rdx = table, rcx = stride)
# Tables hold C string pointers (0 ends). A keyword ending in a letter must not
# be followed by a word character. rax = matched length or 0, rdx = entry.
kw_at:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rbp, rcx
1:  mov r14, [r13]
    test r14, r14
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r14
    call at_kw
    test eax, eax
    jz 3f
    mov rdi, r14
    call av_strlen
    mov r15, rax
    movzx eax, byte ptr [r14 + r15 - 1]
    or eax, 0x20
    sub eax, 'a'
    cmp eax, 25
    ja 2f
    lea rax, [rbx + r15]
    cmp rax, r12
    jae 2f
    movzx edi, byte ptr [rax]
    call is_word
    test eax, eax
    jnz 3f
2:  mov rax, r15
    mov rdx, r13
    jmp 9f
3:  add r13, rbp
    jmp 1b
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# parse_paren(rdi = just after '(', rsi = end): balanced, quote-aware.
# rax,rdx = trimmed inside; rcx = position after the closing ')'
parse_paren:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov rcx, rdi
    mov r8d, 1
1:  cmp rcx, r12
    jae 5f
    movzx eax, byte ptr [rcx]
    cmp eax, 39
    je 2f
    cmp eax, '"'
    je 2f
    cmp eax, '('
    jne 11f
    inc r8
    jmp 4f
11: cmp eax, ')'
    jne 4f
    dec r8
    jz 5f
    jmp 4f
2:  mov edx, eax                      # skip a quoted string
3:  inc rcx
    cmp rcx, r12
    jae 5f
    movzx eax, byte ptr [rcx]
    cmp eax, '\\'
    jne 31f
    inc rcx
    jmp 3b
31: cmp eax, edx
    jne 3b
4:  inc rcx
    jmp 1b
5:  cmp rcx, r12
    cmova rcx, r12
    mov r13, rcx
    mov rdi, rbx
    mov rsi, rcx
    sub rsi, rbx
    call av_trim
    lea rcx, [r13 + 1]
    cmp r13, r12
    jb 6f
    mov rcx, r12
6:  pop r13
    pop r12
    pop rbx
    ret

# parse_paren, then strip one level of quotes
parse_args:
    sub rsp, 8
    call parse_paren
    push rcx
    call unquote
    pop rcx
    add rsp, 8
    ret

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
    mov r9, 1                         # not when the quote occurs inside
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

# rax = 1 if (rdi,rsi) is [A-Za-z0-9_]+
is_ident:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    xor eax, eax
    test r12, r12
    jz 9f
1:  movzx edi, byte ptr [rbx]
    call is_word
    test eax, eax
    jz 9f
    inc rbx
    dec r12
    jnz 1b
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------ block scan --
.macro kwent text, handler
    .pushsection .rodata.viewkw, "a"
    .Lkw\@: .asciz "\text"
    .popsection
    .quad .Lkw\@, \handler
.endm
.macro kwlist text
    .pushsection .rodata.viewkw, "a"
    .Lkl\@: .asciz "\text"
    .popsection
    .quad .Lkl\@
.endm

.section .rodata
.balign 8
openers:
    kwlist "@if("
    kwlist "@unless("
    kwlist "@isset("
    kwlist "@empty("
    kwlist "@auth"
    kwlist "@guest"
    kwlist "@can("
    kwlist "@cannot("
    kwlist "@error("
    kwlist "@foreach("
    kwlist "@forelse("
    .quad 0
closers:
    kwlist "@endif"
    kwlist "@endunless"
    kwlist "@endisset"
    kwlist "@endempty"
    kwlist "@endauth"
    kwlist "@endguest"
    kwlist "@endcan"
    kwlist "@endcannot"
    kwlist "@enderror"
    kwlist "@endforeach"
    kwlist "@endforelse"
    .quad 0
sep_kws:                              # index + 1 = SEP_* kind
    kwlist "@elseif("
    kwlist "@else"
    kwlist "@empty"
    .quad 0
.text

# scan_block(rdi = body start, rsi = end): rax = position of the matching
# closing directive (or end), rdx = its length (0 if missing). The @elseif /
# @else / @empty separators at depth 0 are left in seps / sep_n.
scan_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r15, rdi
    xor r13d, r13d                    # depth
    mov qword ptr [rip + sep_n], 0
1:  cmp rbx, r12
    jae 8f
    movzx eax, byte ptr [rbx]
    cmp eax, '{'
    je .Lsb_brace
    cmp eax, '@'
    jne 7f
    cmp rbx, r15                      # "user@guest.com" is not a directive
    jbe 11f
    movzx edi, byte ptr [rbx - 1]
    call is_word
    test eax, eax
    jnz 7f
11: lea rax, [rbx + 1]
    cmp rax, r12
    jae 7f
    movzx eax, byte ptr [rax]
    cmp eax, '@'
    je 6f
    cmp eax, '{'
    je 6f
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rip + closers]
    mov ecx, 8
    call kw_at
    test rax, rax
    jz 2f
    test r13, r13
    jz 9f
    dec r13
    add rbx, rax
    jmp 1b
2:  mov rdi, rbx
    mov rsi, r12
    lea rdx, [rip + openers]
    mov ecx, 8
    call kw_at
    test rax, rax
    jz 3f
    inc r13
    add rbx, rax
    jmp 1b
3:  test r13, r13
    jnz 7f
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rip + sep_kws]
    mov ecx, 8
    call kw_at
    test rax, rax
    jz 7f
    mov r14, rax
    mov rcx, [rip + sep_n]
    cmp rcx, MAX_SEPS
    jae 4f
    shl rcx, 4
    lea r8, [rip + seps]
    add r8, rcx
    mov [r8], rbx
    lea rcx, [rip + sep_kws]
    sub rdx, rcx
    shr rdx, 3
    inc rdx
    mov [r8 + 8], rdx
    inc qword ptr [rip + sep_n]
4:  add rbx, r14
    jmp 1b
6:  add rbx, 2                        # "@@" / "@{{"
    jmp 1b
.Lsb_brace:                           # skip {{-- comments --}}
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "{{--"
    call at_kw
    test eax, eax
    jz 7f
    lea rdi, [rbx + 4]
    mov rsi, r12
    sub rsi, rdi
    strlit rdx, rcx, "--}}"
    call av_find
    test rax, rax
    js 8f
    lea rbx, [rbx + rax + 8]
    jmp 1b
7:  inc rbx
    jmp 1b
8:  mov rax, r12
    xor edx, edx
    jmp 10f
9:  mov rdx, rax
    mov rax, rbx
10: pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------- values -----
# rax = 1 if value (rdi,rsi) is truthy: not null, not "", not "0"
truthy_val:
    xor eax, eax
    test rdi, rdi
    jz 9f
    test rsi, rsi
    jz 9f
    cmp rsi, 1
    jne 1f
    cmp byte ptr [rdi], '0'
    je 9f
1:  mov eax, 1
9:  ret

# (rax,rdx) = "1" if eax else ""
bool_val:
    test eax, eax
    jz 1f
    lea rax, [rip + one_str]
    mov edx, 1
    ret
1:  lea rax, [rip + empty_str]
    xor edx, edx
    ret

# (rax,rdx) = decimal string of rdi
num_val:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov edi, 24
    call av_alloc
    mov r12, rax
    mov rdi, rbx
    mov rsi, rax
    call av_itoa
    mov rdx, rax
    mov rax, r12
    add rsp, 8
    pop r12
    pop rbx
    ret

# (rax,rdx) = JSON field rdi..rsi of flashed session value (C string rdx key)
flash_json_get:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    test rbx, rbx
    jz 8f
    mov rdi, rdx
    call av_session_get
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rbx
    mov rcx, r12
    call av_json_get
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# old input / first error message for field (rdi,rsi)
.globl av_old
av_old:
old_get:
    cstr rdx, "_old"
    jmp flash_json_get
.globl av_error_for
av_error_for:
errors_get:
    cstr rdx, "_errors"
    jmp flash_json_get

# rax = 1 if the previous request flashed validation errors
errors_any:
    sub rsp, 8
    cstr rdi, "_errors"
    call av_session_get
    xor ecx, ecx
    test rax, rax
    jz 1f
    cmp rdx, 2
    seta cl
1:  mov eax, ecx
    add rsp, 8
    ret

# (rax,rdx) = column (rdi,rsi) of the authenticated user  (auth()->user()->col)
.globl av_auth_user_col
av_auth_user_col:
auth_user_col:
    push rbx
    push r12
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    call is_ident
    test eax, eax
    jz 8f
    call av_auth_id
    test rax, rax
    jz 8f
    mov [rsp], rax
    mov [rsp + 8], rdx
    call av_sb_reset
    cstr rdi, "SELECT "
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    cstr rdi, " FROM users WHERE id = ?"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 24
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
    mov rsi, rsp
    call coll_binds
    call av_db_prepare
    add rsp, 24
    ret

# collection entry rdi, scratch pair at rsi -> rdi = sql, rsi = binds, rdx = n
# ([24] < 0 means [16] is a binds array of -[24] entries)
coll_binds:
    mov rax, [rdi + 16]
    mov rcx, [rdi + 24]
    mov rdi, [rdi + 8]
    test rcx, rcx
    js 2f
    mov [rsi], rax
    mov [rsi + 8], rcx
    xor edx, edx
    test rax, rax
    jz 1f
    mov edx, 1
1:  ret
2:  mov rsi, rax
    mov rdx, rcx
    neg rdx
    ret

# rax = number of rows of collection entry rdi
coll_count:
    push rbx
    sub rsp, 32
    mov rbx, rdi
    call av_sb_reset
    cstr rdi, "SELECT COUNT(*) FROM ("
    call av_sb_cstr
    mov rdi, [rbx + 8]
    call av_sb_cstr
    mov dil, ')'
    call av_sb_char
    call av_sb_finish
    mov [rsp + 16], rax      # count SQL
    mov rdi, rbx
    mov rsi, rsp
    call coll_binds
    mov rdi, [rsp + 16]
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    add rsp, 32
    pop rbx
    ret

# rax = 1 if collection entry rdi has at least one row
coll_has_rows:
    push rbx
    push r12
    sub rsp, 8
    call coll_prepare
    mov r12, rax
    mov rdi, rax
    call sqlite3_step@PLT
    mov ebx, eax
    mov rdi, r12
    call sqlite3_finalize@PLT
    xor eax, eax
    cmp ebx, SQLITE_ROW
    sete al
    add rsp, 8
    pop r12
    pop rbx
    ret

# (rax,rdx) = $loop property (rdi,rsi) of the innermost @foreach
loop_field:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov rax, [rip + loop_n]
    test rax, rax
    jz .Llf_null
    dec rax
    shl rax, 5
    lea r13, [rip + loops]
    add r13, rax
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "index"
    call av_streq_cstr
    test eax, eax
    jz 1f
    mov rdi, [r13 + 16]
    dec rdi
    call num_val
    jmp .Llf_ret
1:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "iteration"
    call av_streq_cstr
    test eax, eax
    jz 2f
    mov rdi, [r13 + 16]
    call num_val
    jmp .Llf_ret
2:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "first"
    call av_streq_cstr
    test eax, eax
    jz 3f
    xor eax, eax
    cmp qword ptr [r13 + 16], 1
    sete al
    call bool_val
    jmp .Llf_ret
3:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "even"
    call av_streq_cstr
    test eax, eax
    jz 4f
    mov rax, [r13 + 16]
    not eax
    and eax, 1
    call bool_val
    jmp .Llf_ret
4:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "odd"
    call av_streq_cstr
    test eax, eax
    jz 5f
    mov rax, [r13 + 16]
    and eax, 1
    call bool_val
    jmp .Llf_ret
5:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "depth"
    call av_streq_cstr
    test eax, eax
    jz 6f
    mov rdi, [rip + loop_n]
    call num_val
    jmp .Llf_ret
6:  cmp qword ptr [r13 + 24], 0       # the rest needs the row count
    jge 61f
    mov rdi, [r13 + 8]
    call coll_count
    mov [r13 + 24], rax
61: mov rdi, rbx
    mov rsi, r12
    cstr rdx, "count"
    call av_streq_cstr
    test eax, eax
    jz 7f
    mov rdi, [r13 + 24]
    call num_val
    jmp .Llf_ret
7:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "last"
    call av_streq_cstr
    test eax, eax
    jz 8f
    mov rax, [r13 + 16]
    cmp rax, [r13 + 24]
    sete al
    movzx eax, al
    call bool_val
    jmp .Llf_ret
8:  mov rdi, rbx
    mov rsi, r12
    cstr rdx, "remaining"
    call av_streq_cstr
    test eax, eax
    jz .Llf_null
    mov rdi, [r13 + 24]
    sub rdi, [r13 + 16]
    call num_val
    jmp .Llf_ret
.Llf_null:
    xor eax, eax
    xor edx, edx
.Llf_ret:
    pop r13
    pop r12
    pop rbx
    ret

# lookup(rdi,rsi = normalized name) -> (rax,rdx), rax = 0 when undefined
.macro name_is text, target
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "\text"
    call av_streq_cstr
    test eax, eax
    jnz \target
.endm
.macro name_starts text, target
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "\text"
    call av_starts_with
    test eax, eax
    jnz \target
.endm

lookup:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    name_starts "env.", .Lk_env
    name_starts "session.", .Lk_session
    name_starts "old.", .Lk_old
    name_is "errors.any", .Lk_errany
    name_starts "errors.", .Lk_errors
    name_is "auth.id", .Lk_authid
    name_is "auth.check", .Lk_authcheck
    name_is "auth.guest", .Lk_authguest
    name_starts "auth.user.", .Lk_authuser
    name_is "csrf_token", .Lk_csrf
    name_starts "loop.", .Lk_loop
    name_is "app.locale", .Lk_locale
    name_is "app.getLocale", .Lk_locale
    # view variables by full name
    mov rdi, rbx
    mov rsi, r12
    call find_var
    test rax, rax
    jnz .Lk_var
    # dotted names ($post->title): the part after the last '.'
    lea rcx, [rbx + r12]
1:  cmp rcx, rbx
    je 2f
    cmp byte ptr [rcx - 1], '.'
    je 2f
    dec rcx
    jmp 1b
2:  mov r13, rcx
    lea r14, [rbx + r12]
    sub r14, rcx
    # current rows, innermost first
    mov r15, [rip + loop_n]
3:  test r15, r15
    jz 6f
    dec r15
    mov rax, r15
    shl rax, 5
    lea rcx, [rip + loops]
    mov rdi, [rcx + rax]
    mov rsi, r13
    mov rdx, r14
    call row_column
    test rcx, rcx
    jz 3b
    jmp .Lk_ret
6:  cmp r13, rbx
    je 7f
    mov rdi, r13
    mov rsi, r14
    call find_var
    test rax, rax
    jnz .Lk_var
7:  mov rdi, rbx                      # a collection: true when it has rows
    mov rsi, r12
    call find_collection
    test rax, rax
    jz .Lk_null
    mov rdi, rax
    call coll_has_rows
    call bool_val
    jmp .Lk_ret
.Lk_var:
    mov rdx, [rax + 24]
    mov rax, [rax + 16]
    jmp .Lk_ret
.Lk_env:
    lea rdi, [rbx + 4]
    lea rsi, [r12 - 4]
    call av_dup
    mov rdi, rax
    call av_env
    jmp .Lk_ret
.Lk_session:
    lea rdi, [rbx + 8]
    lea rsi, [r12 - 8]
    call av_dup
    mov rdi, rax
    call av_session_get
    jmp .Lk_ret
.Lk_old:
    lea rdi, [rbx + 4]
    lea rsi, [r12 - 4]
    call old_get
    jmp .Lk_ret
.Lk_errany:
    call errors_any
    call bool_val
    jmp .Lk_ret
.Lk_errors:
    lea rdi, [rbx + 7]
    lea rsi, [r12 - 7]
    call errors_get
    jmp .Lk_ret
.Lk_authid:
    call av_auth_id
    jmp .Lk_ret
.Lk_authcheck:
    call av_auth_id
    test rax, rax
    setnz al
    movzx eax, al
    call bool_val
    jmp .Lk_ret
.Lk_authguest:
    call av_auth_id
    test rax, rax
    setz al
    movzx eax, al
    call bool_val
    jmp .Lk_ret
.Lk_authuser:
    lea rdi, [rbx + 10]
    lea rsi, [r12 - 10]
    call auth_user_col
    jmp .Lk_ret
.Lk_csrf:
    call av_csrf_token
    jmp .Lk_ret
.Lk_loop:
    lea rdi, [rbx + 5]
    lea rsi, [r12 - 5]
    call loop_field
    jmp .Lk_ret
.Lk_locale:
    call av_locale
    jmp .Lk_ret
.Lk_null:
    xor eax, eax
    xor edx, edx
.Lk_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = var entry named (rdi,rsi) or 0
find_var:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
    lea r14, [rip + vars]
1:  cmp rbx, [rip + var_n]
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

# row_column(rdi = stmt, rsi,rdx = column name) -> (rax,rdx), rcx = 1 found
# (a NULL column is found with rax = 0)
row_column:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call sqlite3_column_count@PLT
    mov r14d, eax
1:  test r14d, r14d
    jz 8f
    dec r14d
    mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_name@PLT
    mov rdx, rax
    mov rdi, r12
    mov rsi, r13
    call av_streq_cstr
    test eax, eax
    jz 1b
    mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_text@PLT
    test rax, rax
    jz 7f
    mov r15, rax
    mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_bytes@PLT
    movsxd rsi, eax
    mov rdi, r15
    call av_dup
    mov ecx, 1
    jmp 9f
7:  xor eax, eax
    xor edx, edx
    mov ecx, 1
    jmp 9f
8:  xor eax, eax
    xor edx, edx
    xor ecx, ecx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ---------------------------------------------------------- expressions ---
# (rax,rdx) = value of expression (rdi,rsi); rax = 0 for null
eval:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, [rip + xp]
    mov r12, [rip + xe]
    mov [rip + xp], rdi
    add rsi, rdi
    mov [rip + xe], rsi
    call ex_ternary
    mov [rip + xp], rbx
    mov [rip + xe], r12
    add rsp, 8
    pop r12
    pop rbx
    ret

# eval_list(rdi,rsi = "a, b, c", rdx = out {p,l}[], rcx = max) -> rax = count
eval_list:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    mov rbx, rdx
    mov r12, rcx
    xor eax, eax
    mov rcx, r12
    shl rcx, 1
1:  test rcx, rcx
    jz 2f
    dec rcx
    mov [rbx + rcx*8], rax
    jmp 1b
2:  mov rax, [rip + xp]
    mov [rsp], rax
    mov rax, [rip + xe]
    mov [rsp + 8], rax
    mov [rip + xp], rdi
    add rsi, rdi
    mov [rip + xe], rsi
    xor r13d, r13d
3:  call skip_ws
    mov rcx, [rip + xp]
    cmp rcx, [rip + xe]
    jae 8f
    call ex_ternary
    cmp r13, r12
    jae 4f
    mov rcx, r13
    shl rcx, 4
    mov [rbx + rcx], rax
    mov [rbx + rcx + 8], rdx
    inc r13
4:  call skip_ws
    mov rcx, [rip + xp]
    cmp rcx, [rip + xe]
    jae 8f
    cmp byte ptr [rcx], ','
    jne 8f
    inc rcx
    mov [rip + xp], rcx
    jmp 3b
8:  mov rax, [rsp]
    mov [rip + xp], rax
    mov rax, [rsp + 8]
    mov [rip + xe], rax
    mov rax, r13
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

skip_ws:
    mov rax, [rip + xp]
    mov rcx, [rip + xe]
1:  cmp rax, rcx
    jae 2f
    cmp byte ptr [rax], ' '
    ja 2f
    inc rax
    jmp 1b
2:  mov [rip + xp], rax
    ret

# rax = 1 (and consumed) if the input continues with C string rdi
xmatch:
    push rbx
    mov rbx, rdi
    call skip_ws
    mov rdi, [rip + xp]
    mov rsi, [rip + xe]
    mov rdx, rbx
    call at_kw
    test eax, eax
    jz 9f
    mov rdi, rbx
    call av_strlen
    add [rip + xp], rax
    mov eax, 1
9:  pop rbx
    ret

# c ? a : b  and  a ?: b  (lowest precedence)
ex_ternary:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call ex_coalesce
    mov rbx, rax
    mov r12, rdx
    call peek
    cmp eax, '?'
    jne 9f
    mov rcx, [rip + xp]
    inc rcx
    mov [rip + xp], rcx
    mov rdi, rbx
    mov rsi, r12
    call truthy_val
    mov r15d, eax
    call peek
    cmp eax, ':'
    jne 1f
    inc qword ptr [rip + xp]          # a ?: b
    call ex_ternary
    test r15d, r15d
    jnz 9f
    mov rbx, rax
    mov r12, rdx
    jmp 9f
1:  call ex_ternary
    mov r13, rax
    mov r14, rdx
    call peek
    cmp eax, ':'
    jne 2f
    inc qword ptr [rip + xp]
2:  call ex_ternary
    test r15d, r15d
    jz 3f
    mov rax, r13
    mov rdx, r14
3:  mov rbx, rax
    mov r12, rdx
9:  mov rax, rbx
    mov rdx, r12
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

ex_coalesce:
    push rbx
    push r12
    push r13
    call ex_or
    mov rbx, rax
    mov r12, rdx
1:  cstr rdi, "??"
    call xmatch
    test eax, eax
    jz 9f
    call ex_or
    test rbx, rbx
    jnz 1b
    mov rbx, rax
    mov r12, rdx
    jmp 1b
9:  mov rax, rbx
    mov rdx, r12
    pop r13
    pop r12
    pop rbx
    ret

ex_or:
    push rbx
    push r12
    push r13
    call ex_and
    mov rbx, rax
    mov r12, rdx
1:  cstr rdi, "||"
    call xmatch
    test eax, eax
    jz 9f
    call ex_and
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    mov r13d, eax
    mov rdi, rbx
    mov rsi, r12
    call truthy_val
    or eax, r13d
    call bool_val
    mov rbx, rax
    mov r12, rdx
    jmp 1b
9:  mov rax, rbx
    mov rdx, r12
    pop r13
    pop r12
    pop rbx
    ret

ex_and:
    push rbx
    push r12
    push r13
    call ex_not
    mov rbx, rax
    mov r12, rdx
1:  cstr rdi, "&&"
    call xmatch
    test eax, eax
    jz 9f
    call ex_not
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    mov r13d, eax
    mov rdi, rbx
    mov rsi, r12
    call truthy_val
    and eax, r13d
    call bool_val
    mov rbx, rax
    mov r12, rdx
    jmp 1b
9:  mov rax, rbx
    mov rdx, r12
    pop r13
    pop r12
    pop rbx
    ret

ex_not:
    sub rsp, 8
    call skip_ws
    mov rax, [rip + xp]
    cmp rax, [rip + xe]
    jae 1f
    cmp byte ptr [rax], '!'
    jne 1f
    lea rcx, [rax + 1]
    cmp rcx, [rip + xe]
    jae 0f
    cmp byte ptr [rcx], '='
    je 1f
0:  mov [rip + xp], rcx
    call ex_not
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    xor eax, 1
    call bool_val
    add rsp, 8
    ret
1:  add rsp, 8
    jmp ex_cmp

.section .rodata
.balign 8
cmp_ops:
    kwlist "==="
    .quad 1
    kwlist "!=="
    .quad 2
    kwlist "=="
    .quad 1
    kwlist "!="
    .quad 2
    kwlist "<>"
    .quad 2
    kwlist "<="
    .quad 3
    kwlist ">="
    .quad 4
    kwlist "<"
    .quad 5
    kwlist ">"
    .quad 6
    .quad 0, 0
.text

ex_cmp:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call ex_concat
    mov rbx, rax
    mov r12, rdx
    lea r15, [rip + cmp_ops]
1:  mov rdi, [r15]
    test rdi, rdi
    jz 8f
    call xmatch
    test eax, eax
    jnz 2f
    add r15, 16
    jmp 1b
2:  mov r13, [r15 + 8]
    call ex_concat
    mov rcx, rdx
    mov rdx, rax
    mov rdi, rbx
    mov rsi, r12
    call compare
    mov ecx, eax
    xor eax, eax
    cmp r13, 1
    jne 3f
    test ecx, ecx
    sete al
    jmp 7f
3:  cmp r13, 2
    jne 4f
    test ecx, ecx
    setne al
    jmp 7f
4:  cmp r13, 3
    jne 5f
    cmp ecx, 0
    setle al
    jmp 7f
5:  cmp r13, 4
    jne 6f
    cmp ecx, 0
    setge al
    jmp 7f
6:  cmp r13, 5
    jne 61f
    cmp ecx, 0
    setl al
    jmp 7f
61: cmp ecx, 0
    setg al
7:  call bool_val
    jmp 9f
8:  mov rax, rbx
    mov rdx, r12
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = next unconsumed byte (after spaces) or -1 at the end
peek:
    sub rsp, 8
    call skip_ws
    add rsp, 8
    mov rcx, [rip + xp]
    mov rax, -1
    cmp rcx, [rip + xe]
    jae 1f
    movzx eax, byte ptr [rcx]
1:  ret

# a . b   (string concatenation, below + and -, as in PHP 8)
ex_concat:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call ex_add
    mov rbx, rax
    mov r12, rdx
1:  call peek
    cmp eax, '.'
    jne 9f
    inc qword ptr [rip + xp]
    call ex_add
    mov r13, rax
    mov r14, rdx
    lea rdi, [r12 + r14 + 1]
    call av_alloc
    mov r15, rax
    mov rdi, rax
    mov rsi, rbx
    mov rcx, r12
    test rsi, rsi
    jz 2f
    rep movsb
2:  mov rsi, r13
    mov rcx, r14
    test rsi, rsi
    jz 3f
    rep movsb
3:  mov rbx, r15
    add r12, r14
    jmp 1b
9:  mov rax, rbx
    mov rdx, r12
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# a + b, a - b
ex_add:
    push rbx
    push r12
    push r13
    call ex_mul
    mov rbx, rax
    mov r12, rdx
1:  call peek
    cmp eax, '+'
    je 2f
    cmp eax, '-'
    jne 9f
    mov rcx, [rip + xp]               # not "->"
    lea rdx, [rcx + 1]
    cmp rdx, [rip + xe]
    jae 2f
    cmp byte ptr [rdx], '>'
    je 9f
2:  mov r13d, eax
    inc qword ptr [rip + xp]
    call ex_mul
    mov r8d, r13d
    mov rcx, rdx
    mov rdx, rax
    mov rdi, rbx
    mov rsi, r12
    call arith
    mov rbx, rax
    mov r12, rdx
    jmp 1b
9:  mov rax, rbx
    mov rdx, r12
    pop r13
    pop r12
    pop rbx
    ret

# a * b, a / b, a % b
ex_mul:
    push rbx
    push r12
    push r13
    call ex_primary
    mov rbx, rax
    mov r12, rdx
1:  call peek
    cmp eax, '*'
    je 2f
    cmp eax, '/'
    je 2f
    cmp eax, '%'
    jne 9f
2:  mov r13d, eax
    inc qword ptr [rip + xp]
    call ex_primary
    mov r8d, r13d
    mov rcx, rdx
    mov rdx, rax
    mov rdi, rbx
    mov rsi, r12
    call arith
    mov rbx, rax
    mov r12, rdx
    jmp 1b
9:  mov rax, rbx
    mov rdx, r12
    pop r13
    pop r12
    pop rbx
    ret

# arith(rdi,rsi = a, rdx,rcx = b, r8d = '+' '-' '*' '/' '%') -> number text.
# Division or modulo by zero gives null.
arith:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov r12, rdx
    mov r13, rcx
    mov r15d, r8d
    xorpd xmm0, xmm0
    test rdi, rdi
    jz 1f
    call av_to_double
1:  movsd [rsp], xmm0
    xorpd xmm0, xmm0
    test r12, r12
    jz 2f
    mov rdi, r12
    mov rsi, r13
    call av_to_double
2:  movsd xmm1, xmm0
    movsd xmm0, [rsp]
    cmp r15d, '+'
    jne 3f
    addsd xmm0, xmm1
    jmp 7f
3:  cmp r15d, '-'
    jne 4f
    subsd xmm0, xmm1
    jmp 7f
4:  cmp r15d, '*'
    jne 5f
    mulsd xmm0, xmm1
    jmp 7f
5:  xorpd xmm2, xmm2
    ucomisd xmm1, xmm2
    je 8f
    cmp r15d, '/'
    jne 6f
    divsd xmm0, xmm1
    jmp 7f
6:  cvttsd2si rax, xmm0               # % works on integers, like PHP
    cvttsd2si rcx, xmm1
    test rcx, rcx
    jz 8f
    cqo
    idiv rcx
    cvtsi2sd xmm0, rdx
7:  movsd [rsp], xmm0
    mov edi, 32
    call av_alloc
    mov rbx, rax
    mov rdi, rax
    mov esi, 32
    cstr rdx, "%.15g"
    movsd xmm0, [rsp]
    mov eax, 1
    call snprintf@PLT
    movsxd rdx, eax
    mov rax, rbx
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# compare(rdi,rsi = a, rdx,rcx = b) -> eax -1 / 0 / 1
# numerically when both are numeric, else bytewise; null counts as ""
compare:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    test rbx, rbx
    jnz 1f
    lea rbx, [rip + empty_str]
    xor r12d, r12d
1:  test r13, r13
    jnz 2f
    lea r13, [rip + empty_str]
    xor r14d, r14d
2:  mov rdi, rbx
    mov rsi, r12
    call av_is_numeric
    test eax, eax
    jz 5f
    mov rdi, r13
    mov rsi, r14
    call av_is_numeric
    test eax, eax
    jz 5f
    mov rdi, rbx
    mov rsi, r12
    call av_to_double
    movsd [rsp], xmm0
    mov rdi, r13
    mov rsi, r14
    call av_to_double
    movsd xmm1, xmm0
    movsd xmm0, [rsp]
    ucomisd xmm0, xmm1
    ja .Lc_gt
    jb .Lc_lt
    jmp .Lc_eq
5:  mov rcx, r12
    cmp rcx, r14
    cmova rcx, r14
    xor edx, edx
6:  cmp rdx, rcx
    jae 7f
    movzx eax, byte ptr [rbx + rdx]
    movzx r8d, byte ptr [r13 + rdx]
    cmp eax, r8d
    ja .Lc_gt
    jb .Lc_lt
    inc rdx
    jmp 6b
7:  cmp r12, r14
    ja .Lc_gt
    jb .Lc_lt
.Lc_eq:
    xor eax, eax
    jmp 9f
.Lc_gt:
    mov eax, 1
    jmp 9f
.Lc_lt:
    mov eax, -1
9:  add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

ex_primary:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 72                       # [rsp] call arguments: 4 x {p,l}
    call skip_ws
    mov rbx, [rip + xp]
    mov r12, [rip + xe]
    cmp rbx, r12
    jae .Lp_null
    movzx eax, byte ptr [rbx]
    cmp eax, '('
    je .Lp_paren
    cmp eax, 39
    je .Lp_str
    cmp eax, '"'
    je .Lp_str
    cmp eax, '-'
    je .Lp_minus
    lea ecx, [rax - '0']
    cmp ecx, 9
    jbe .Lp_num
    cmp eax, '$'
    je .Lp_name
    mov edi, eax
    call is_word
    test eax, eax
    jnz .Lp_name
    jmp .Lp_null

.Lp_paren:
    inc rbx
    mov [rip + xp], rbx
    call ex_ternary
    mov rbx, rax
    mov r13, rdx
    call skip_ws
    mov rcx, [rip + xp]
    cmp rcx, [rip + xe]
    jae 1f
    cmp byte ptr [rcx], ')'
    jne 1f
    inc rcx
    mov [rip + xp], rcx
1:  mov rax, rbx
    mov rdx, r13
    jmp .Lp_ret

.Lp_str:
    mov r13d, eax                     # the quote
    lea r14, [rbx + 1]
    mov rcx, r14
    xor r15d, r15d                    # saw a backslash
1:  cmp rcx, r12
    jae 3f
    movzx eax, byte ptr [rcx]
    cmp eax, '\\'
    jne 2f
    mov r15d, 1
    add rcx, 2
    jmp 1b
2:  cmp eax, r13d
    je 3f
    inc rcx
    jmp 1b
3:  cmp rcx, r12
    cmova rcx, r12
    mov rdx, rcx
    sub rdx, r14
    cmp rcx, r12
    jae 4f
    inc rcx
4:  mov [rip + xp], rcx
    mov rax, r14
    test r15d, r15d
    jz .Lp_ret
    mov rdi, rax                      # drop the escaping backslashes
    mov rsi, rdx
    call av_dup
    xor ecx, ecx
    xor r8d, r8d
5:  cmp rcx, rdx
    jae 6f
    movzx r9d, byte ptr [rax + rcx]
    cmp r9d, '\\'
    jne 51f
    inc rcx
    cmp rcx, rdx
    jae 6f
    movzx r9d, byte ptr [rax + rcx]
51: mov [rax + r8], r9b
    inc r8
    inc rcx
    jmp 5b
6:  mov rdx, r8
    jmp .Lp_ret

.Lp_minus:
    lea rcx, [rbx + 1]
    cmp rcx, r12
    jae .Lp_null
    movzx eax, byte ptr [rcx]
    sub eax, '0'
    cmp eax, 9
    ja .Lp_null
.Lp_num:
    lea rcx, [rbx + 1]
1:  cmp rcx, r12
    jae 2f
    movzx eax, byte ptr [rcx]
    cmp eax, '.'
    je 11f
    sub eax, '0'
    cmp eax, 9
    ja 2f
11: inc rcx
    jmp 1b
2:  mov [rip + xp], rcx
    mov rax, rbx
    mov rdx, rcx
    sub rdx, rbx
    jmp .Lp_ret

.Lp_name:
    # copy the name into nbuf: drop '$', "->" becomes '.', "()->" chains
    # collapse ($errors->first, auth()->user()->name)
    lea r13, [rip + nbuf]
    xor r14d, r14d
    mov rcx, rbx
1:  cmp rcx, r12
    jae 5f
    movzx eax, byte ptr [rcx]
    cmp eax, '$'
    je 4f
    cmp eax, '.'
    je 3f
    cmp eax, '-'
    jne 11f
    lea rdx, [rcx + 1]
    cmp rdx, r12
    jae 5f
    cmp byte ptr [rdx], '>'
    jne 5f
    cmp r14, 120
    jae 10f
    mov byte ptr [r13 + r14], '.'
    inc r14
10: add rcx, 2
    jmp 1b
11: cmp eax, '('
    jne 12f
    lea rdx, [rcx + 3]
    cmp rdx, r12
    jae 5f
    cmp byte ptr [rcx + 1], ')'
    jne 5f
    cmp byte ptr [rcx + 2], '-'
    jne 5f
    cmp byte ptr [rcx + 3], '>'
    jne 5f
    add rcx, 2
    jmp 1b
12: mov edi, eax
    call is_word
    test eax, eax
    jz 5f
3:  cmp r14, 120
    jae 4f
    movzx eax, byte ptr [rcx]
    mov [r13 + r14], al
    inc r14
4:  inc rcx
    jmp 1b
5:  mov [rip + xp], rcx
    mov rdi, r13
    mov rsi, r14
    call av_dup
    mov r13, rax
    mov r14, rdx
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "true"
    call av_streq_cstr
    test eax, eax
    jz 1f
    mov eax, 1
    call bool_val
    jmp .Lp_ret
1:  mov rdi, r13
    mov rsi, r14
    cstr rdx, "false"
    call av_streq_cstr
    test eax, eax
    jz 2f
    xor eax, eax
    call bool_val
    jmp .Lp_ret
2:  mov rdi, r13
    mov rsi, r14
    cstr rdx, "null"
    call av_streq_cstr
    test eax, eax
    jnz .Lp_null
    call skip_ws
    mov rcx, [rip + xp]
    cmp rcx, [rip + xe]
    jae .Lp_lookup
    cmp byte ptr [rcx], '('
    jne .Lp_lookup
    inc rcx
    mov [rip + xp], rcx
    xor eax, eax                      # a call: parse up to 4 arguments
    mov ecx, 8
3:  dec ecx
    mov [rsp + rcx*8], rax
    jnz 3b
    xor r15d, r15d
4:  call skip_ws
    mov rcx, [rip + xp]
    cmp rcx, [rip + xe]
    jae 8f
    cmp byte ptr [rcx], ')'
    je 7f
    call ex_ternary
    cmp r15, 4
    jae 5f
    mov rcx, r15
    shl rcx, 4
    mov [rsp + rcx], rax
    mov [rsp + rcx + 8], rdx
    inc r15
5:  call skip_ws
    mov rcx, [rip + xp]
    cmp rcx, [rip + xe]
    jae 8f
    cmp byte ptr [rcx], ','
    jne 6f
    inc rcx
    mov [rip + xp], rcx
    jmp 4b
6:  cmp byte ptr [rcx], ')'
    jne 8f
7:  inc rcx
    mov [rip + xp], rcx
8:  mov rdi, r13
    mov rsi, r14
    mov rdx, rsp
    mov rcx, r15
    call call_fn
    jmp .Lp_ret
.Lp_lookup:
    mov rdi, r13
    mov rsi, r14
    call lookup
    jmp .Lp_ret
.Lp_null:
    xor eax, eax
    xor edx, edx
.Lp_ret:
    add rsp, 72
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# call_fn(rdi,rsi = name, rdx = args {p,l}[4], rcx = count) -> (rax,rdx)
call_fn:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    name_is "old", .Lf_old
    name_is "__", .Lf_trans
    name_is "trans", .Lf_trans
    name_is "route", .Lf_route
    name_is "url", .Lf_url
    name_is "asset", .Lf_asset
    name_is "session", .Lf_session
    name_is "env", .Lf_env
    name_is "csrf_token", .Lf_csrf
    name_is "errors.has", .Lf_errhas
    name_is "errors.first", .Lf_errfirst
    name_is "errors.any", .Lf_errany
    name_is "can", .Lf_can
    name_is "cannot", .Lf_cannot
    name_is "strtoupper", .Lf_upper
    name_is "strtolower", .Lf_lower
    name_is "ucfirst", .Lf_ucfirst
    name_is "e", .Lf_a0
    test r14, r14                     # auth()->check(), $loop->first() ...
    jnz .Lf_null
    mov rdi, rbx
    mov rsi, r12
    call lookup
    jmp .Lf_ret
.Lf_a0:
    mov rax, [r13]
    mov rdx, [r13 + 8]
    jmp .Lf_ret
.Lf_old:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    call old_get
.Lf_default:                          # (rax,rdx) or the second argument
    test rax, rax
    jnz .Lf_ret
    cmp r14, 2
    jb .Lf_ret
    mov rax, [r13 + 16]
    mov rdx, [r13 + 24]
    jmp .Lf_ret
.Lf_trans:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    test rdi, rdi
    jz .Lf_null
    call av_trans
    jmp .Lf_ret
.Lf_route:
    test r14, r14
    jz .Lf_null
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    lea rdx, [r13 + 16]
    lea rcx, [r14 - 1]
    call av_route_url
    mov rdi, rax
    mov rsi, rdx
    call av_url
    jmp .Lf_ret
.Lf_url:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    test rdi, rdi
    jz .Lf_null
    call av_url
    jmp .Lf_ret
.Lf_asset:
    mov rbx, [r13]
    mov r12, [r13 + 8]
    test rbx, rbx
    jz .Lf_null
    call av_sb_reset
    mov dil, '/'
    call av_sb_char
    test r12, r12
    jz 1f
    cmp byte ptr [rbx], '/'
    jne 1f
    inc rbx
    dec r12
1:  mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    jmp .Lf_ret
.Lf_session:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    test rdi, rdi
    jz .Lf_null
    call av_dup
    mov rdi, rax
    call av_session_get
    jmp .Lf_default
.Lf_env:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    test rdi, rdi
    jz .Lf_null
    call av_dup
    mov rdi, rax
    call av_env
    jmp .Lf_default
.Lf_csrf:
    call av_csrf_token
    jmp .Lf_ret
.Lf_errhas:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    call errors_get
    test rax, rax
    setnz al
    movzx eax, al
    call bool_val
    jmp .Lf_ret
.Lf_errfirst:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    call errors_get
    test rax, rax
    jnz .Lf_ret
    xor eax, eax
    call bool_val
    jmp .Lf_ret
.Lf_errany:
    call errors_any
    call bool_val
    jmp .Lf_ret
.Lf_can:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    mov rdx, [r13 + 16]
    mov rcx, [r13 + 24]
    call av_allows
    call bool_val
    jmp .Lf_ret
.Lf_cannot:
    mov rdi, [r13]
    mov rsi, [r13 + 8]
    mov rdx, [r13 + 16]
    mov rcx, [r13 + 24]
    call av_allows
    xor eax, 1
    call bool_val
    jmp .Lf_ret
.Lf_upper:
    mov ebp, 1
    jmp 1f
.Lf_lower:
    mov ebp, 2
    jmp 1f
.Lf_ucfirst:
    mov ebp, 3
1:  mov rdi, [r13]
    mov rsi, [r13 + 8]
    test rdi, rdi
    jz .Lf_null
    call av_dup
    xor ecx, ecx
2:  cmp rcx, rdx
    jae .Lf_ret
    movzx r8d, byte ptr [rax + rcx]
    cmp ebp, 2
    je 3f
    lea r9d, [r8 - 'a']               # to upper
    cmp r9d, 25
    ja 4f
    sub r8d, 32
    jmp 4f
3:  lea r9d, [r8 - 'A']               # to lower
    cmp r9d, 25
    ja 4f
    add r8d, 32
4:  mov [rax + rcx], r8b
    cmp ebp, 3
    je .Lf_ret
    inc rcx
    jmp 2b
.Lf_null:
    xor eax, eax
    xor edx, edx
.Lf_ret:
    add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------ sections ----
section_add:    # rdi,rsi = name; rdx,rcx = body; r8 = 1 literal text (first wins)
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r15, r8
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
    imul rax, rax, 48
    lea rcx, [rip + sections]
    add rcx, rax
    mov [rcx], rbx
    mov [rcx + 8], r12
    mov [rcx + 16], r13
    mov [rcx + 24], r14
    mov [rcx + 32], r15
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
    add r14, 48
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
    xor ecx, ecx                      # inline form: @section('title', 'Value')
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
    call eval                         # inline value: an escaped expression
    test rax, rax
    jnz 5f
    lea rax, [rip + empty_str]
    xor edx, edx
5:  mov rcx, rdx
    mov rdx, rax
    mov rdi, r15
    mov rsi, [rsp + 8]
    mov r8d, 1
    call section_add
    jmp 1b
3:  mov rdi, rbx                      # block form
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
    xor r8d, r8d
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

.section .rodata
.balign 8
directives:
    kwent "@@", .Ld_at2
    kwent "@{{", .Ld_lbrace
    kwent "@if(", .Ld_if
    kwent "@unless(", .Ld_unless
    kwent "@isset(", .Ld_isset
    kwent "@empty(", .Ld_empty
    kwent "@auth", .Ld_auth
    kwent "@guest", .Ld_guest
    kwent "@can(", .Ld_can
    kwent "@cannot(", .Ld_cannot
    kwent "@error(", .Ld_error
    kwent "@foreach(", .Ld_foreach
    kwent "@forelse(", .Ld_forelse
    kwent "@yield(", .Ld_yield
    kwent "@section(", .Ld_section
    kwent "@extends(", .Ld_extends
    kwent "@include(", .Ld_include
    kwent "@csrf", .Ld_csrf
    kwent "@method(", .Ld_method
    kwent "@lang(", .Ld_lang
    kwent "@json(", .Ld_json
    kwent "@checked(", .Ld_checked
    kwent "@selected(", .Ld_selected
    kwent "@disabled(", .Ld_disabled
    kwent "@readonly(", .Ld_readonly
    kwent "@required(", .Ld_required
    .quad 0, 0
.text

# render(rdi = template, rsi = len)
# frame: [rsp] .. [rsp+72] locals, [rsp+80] start of this range
render:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 88
    mov rbx, rdi
    lea r12, [rdi + rsi]
    mov [rsp + 80], rdi
.Lr_loop:
    cmp rbx, r12
    jae .Lr_done
    movzx eax, byte ptr [rbx]
    cmp al, '{'
    je .Lr_brace
    cmp al, '@'
    je .Lr_at
.Lr_text:
    lea r13, [rbx + 1]                # copy a run of plain text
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
    cstr rdx, "{{--"
    call at_kw
    test eax, eax
    jnz .Lr_comment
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
.Lr_comment:
    lea rdi, [rbx + 4]
    mov rsi, r12
    sub rsi, rdi
    strlit rdx, rcx, "--}}"
    call av_find
    test rax, rax
    js .Lr_done
    lea rbx, [rbx + rax + 8]
    jmp .Lr_loop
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
    call eval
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
    call eval
    mov rdi, rax
    mov rsi, rdx
    call av_out
    lea rbx, [rbx + r13 + 6]
    jmp .Lr_loop

.Lr_at:
    cmp rbx, [rsp + 80]               # "user@guest.com" is text
    jbe 1f
    movzx edi, byte ptr [rbx - 1]
    call is_word
    test eax, eax
    jnz .Lr_text
1:  mov rdi, rbx
    mov rsi, r12
    lea rdx, [rip + directives]
    mov ecx, 16
    call kw_at
    test rax, rax
    jz .Lr_text
    lea r13, [rbx + rax]              # just after the keyword
    jmp [rdx + 8]

.Ld_at2:
    mov dil, '@'
    call av_out_char
    add rbx, 2
    jmp .Lr_loop
.Ld_lbrace:
    strlit rdi, rsi, "{{"
    call av_out
    add rbx, 3
    jmp .Lr_loop

# --- conditionals: r14d = condition, r13 = body start
.Ld_if:
    call .Lr_paren_eval
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    mov r14d, eax
    jmp .Lr_cond
.Ld_unless:
    call .Lr_paren_eval
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    xor eax, 1
    mov r14d, eax
    jmp .Lr_cond
.Ld_isset:
    call .Lr_paren_eval
    xor r14d, r14d
    test rax, rax
    setnz r14b
    jmp .Lr_cond
.Ld_empty:
    call .Lr_paren_eval
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    xor eax, 1
    mov r14d, eax
    jmp .Lr_cond
.Ld_auth:
    call .Lr_opt_paren
    call av_auth_id
    xor r14d, r14d
    test rax, rax
    setnz r14b
    jmp .Lr_cond
.Ld_guest:
    call .Lr_opt_paren
    call av_auth_id
    xor r14d, r14d
    test rax, rax
    setz r14b
    jmp .Lr_cond
.Ld_can:
    xor ebp, ebp
    jmp 1f
.Ld_cannot:
    mov ebp, 1
1:  mov rdi, r13
    mov rsi, r12
    call parse_paren
    mov r13, rcx
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rsp
    mov ecx, 2
    call eval_list
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 24]
    call av_allows
    xor eax, ebp
    mov r14d, eax
    jmp .Lr_cond
.Ld_error:
    call .Lr_paren_eval
    mov rdi, rax
    mov rsi, rdx
    call errors_get
    xor r14d, r14d
    test rax, rax
    jz .Lr_cond
    mov rsi, rax
    cstr rdi, "message"
    call av_view_with
    mov r14d, 1
    jmp .Lr_cond

.Lr_cond:
    mov rdi, r13
    mov rsi, r12
    call scan_block
    mov r15, rax                      # closing directive
    mov [rsp], rdx                    # its length
    test r14d, r14d
    jz 2f
    mov rsi, r15                      # true: up to the first separator
    cmp qword ptr [rip + sep_n], 0
    je 1f
    mov rsi, [rip + seps]
1:  mov rdi, r13
    sub rsi, r13
    call render
    jmp .Lr_cond_end
2:  xor ebp, ebp
3:  cmp rbp, [rip + sep_n]
    jae .Lr_cond_end
    mov rax, rbp
    shl rax, 4
    lea rcx, [rip + seps]
    add rcx, rax
    mov r14, [rcx]
    mov rax, [rcx + 8]
    cmp rax, SEP_ELSEIF
    je 4f
    cmp rax, SEP_ELSE
    je 5f
    inc rbp
    jmp 3b
4:  lea rdi, [r14 + 8]
    mov rsi, r15
    call parse_paren
    mov r13, rcx
    mov rdi, rax
    mov rsi, rdx
    call eval
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    test eax, eax
    jnz 6f
    inc rbp
    jmp 3b
5:  lea r13, [r14 + 5]
6:  lea rax, [rbp + 1]                # body ends at the next separator
    mov rsi, r15
    cmp rax, [rip + sep_n]
    jae 7f
    shl rax, 4
    lea rcx, [rip + seps]
    mov rsi, [rcx + rax]
7:  mov rdi, r13
    sub rsi, r13
    call render
.Lr_cond_end:
    mov rbx, r15
    add rbx, [rsp]
    jmp .Lr_loop

# --- loops
.Ld_foreach:
    mov qword ptr [rsp + 8], 0
    jmp 1f
.Ld_forelse:
    mov qword ptr [rsp + 8], 1
1:  mov rdi, r13
    mov rsi, r12
    call parse_paren
    mov r13, rcx                      # body start
    lea r8, [rax + rdx]               # collection name: first word, no '$'
    mov rcx, rax
    cmp rcx, r8
    jae 2f
    cmp byte ptr [rcx], '$'
    jne 2f
    inc rcx
2:  mov [rsp + 16], rcx
    mov r14, rcx
3:  cmp r14, r8
    jae 4f
    movzx edi, byte ptr [r14]
    call is_word
    test eax, eax
    jz 4f
    inc r14
    jmp 3b
4:  sub r14, [rsp + 16]
    mov [rsp + 24], r14
    mov rdi, r13
    mov rsi, r12
    call scan_block
    mov [rsp + 32], rax               # closing directive
    mov [rsp + 40], rdx
    mov [rsp + 48], rax               # body end
    mov qword ptr [rsp + 56], 0       # @empty position
    mov qword ptr [rsp + 64], 0       # rows rendered
    cmp qword ptr [rsp + 8], 0
    je 6f
    xor ecx, ecx
5:  cmp rcx, [rip + sep_n]
    jae 6f
    mov rax, rcx
    shl rax, 4
    lea rdx, [rip + seps]
    add rdx, rax
    inc rcx
    cmp qword ptr [rdx + 8], SEP_EMPTY
    jne 5b
    mov rax, [rdx]
    mov [rsp + 48], rax
    mov [rsp + 56], rax
6:  mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call find_collection
    test rax, rax
    jz .Lfe_after
    mov r14, rax
    mov rdi, rax
    call coll_prepare
    mov r15, rax
    mov rcx, [rip + loop_n]
    cmp rcx, MAX_LOOPS
    jae .Lfe_fin
    shl rcx, 5
    lea rdx, [rip + loops]
    add rdx, rcx
    mov [rdx], r15
    mov [rdx + 8], r14
    mov qword ptr [rdx + 16], 0
    mov qword ptr [rdx + 24], -1
    inc qword ptr [rip + loop_n]
7:  mov rdi, r15
    call sqlite3_step@PLT
    cmp eax, SQLITE_ROW
    jne 8f
    mov rax, [rip + loop_n]
    dec rax
    shl rax, 5
    lea rcx, [rip + loops]
    inc qword ptr [rcx + rax + 16]
    inc qword ptr [rsp + 64]
    mov rdi, r13
    mov rsi, [rsp + 48]
    sub rsi, r13
    call render
    jmp 7b
8:  dec qword ptr [rip + loop_n]
.Lfe_fin:
    mov rdi, r15
    call sqlite3_finalize@PLT
.Lfe_after:
    cmp qword ptr [rsp + 64], 0
    jne 9f
    mov rdi, [rsp + 56]
    test rdi, rdi
    jz 9f
    add rdi, 6
    mov rsi, [rsp + 32]
    sub rsi, rdi
    call render
9:  mov rbx, [rsp + 32]
    add rbx, [rsp + 40]
    jmp .Lr_loop

# --- layouts
.Ld_yield:
    mov rdi, r13
    mov rsi, r12
    call parse_paren
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rsp
    mov ecx, 2
    call eval_list
    mov r14, rax
    mov rdi, [rsp]
    test rdi, rdi
    jz .Lr_loop
    mov rsi, [rsp + 8]
    call section_find
    test rax, rax
    jz 1f
    mov rdi, [rax + 16]
    mov rsi, [rax + 24]
    cmp qword ptr [rax + 32], 2
    je 3f
    cmp qword ptr [rax + 32], 0
    jne 2f
    call render
    jmp .Lr_loop
3:  call rdi
    jmp .Lr_loop
2:  call av_out_html
    jmp .Lr_loop
1:  cmp r14, 2
    jb .Lr_loop
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    test rdi, rdi
    jz .Lr_loop
    call av_out_html
    jmp .Lr_loop

.Ld_section:                          # collected by render_top; skip here
    mov rdi, r13
    mov rsi, r12
    call parse_args
    mov rbx, rcx
    xor ecx, ecx
1:  cmp rcx, rdx
    jae 2f
    cmp byte ptr [rax + rcx], ','
    je .Lr_loop                       # inline form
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

.Ld_extends:
    mov rdi, r13
    mov rsi, r12
    call parse_paren
    mov rbx, rcx
    jmp .Lr_loop

.Ld_include:
    call .Lr_paren_eval
    test rax, rax
    jz .Lr_loop
    mov rdi, rax
    mov rsi, rdx
    call load_view_n
    test rax, rax
    jz .Lr_loop
    mov rdi, rax
    mov rsi, rdx
    call render
    jmp .Lr_loop

# --- forms and helpers
.Ld_csrf:
    mov rbx, r13
    cstr rdi, "<input type=\"hidden\" name=\"_token\" value=\""
    call av_out_cstr
    call av_csrf_token
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
    cstr rdi, "\">"
    call av_out_cstr
    jmp .Lr_loop

.Ld_method:
    call .Lr_paren_eval
    mov r14, rax
    mov r15, rdx
    cstr rdi, "<input type=\"hidden\" name=\"_method\" value=\""
    call av_out_cstr
    mov rdi, r14
    mov rsi, r15
    call av_out_html
    cstr rdi, "\">"
    call av_out_cstr
    jmp .Lr_loop

.Ld_lang:
    call .Lr_paren_eval
    test rax, rax
    jz .Lr_loop
    mov rdi, rax
    mov rsi, rdx
    call av_trans
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
    jmp .Lr_loop

.Ld_json:
    call .Lr_paren_eval
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_out_json_str
    jmp .Lr_loop
1:  cstr rdi, "null"
    call av_out_cstr
    jmp .Lr_loop

.Ld_checked:
    cstr r14, " checked"
    jmp .Lr_attr
.Ld_selected:
    cstr r14, " selected"
    jmp .Lr_attr
.Ld_disabled:
    cstr r14, " disabled"
    jmp .Lr_attr
.Ld_readonly:
    cstr r14, " readonly"
    jmp .Lr_attr
.Ld_required:
    cstr r14, " required"
.Lr_attr:
    call .Lr_paren_eval
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    test eax, eax
    jz .Lr_loop
    mov rdi, r14
    call av_out_cstr
    jmp .Lr_loop

# Evaluate the "(expr)" at r13; afterwards rbx and r13 point past ')'.
# Called from inside render (one extra return address on the stack).
.Lr_paren_eval:
    sub rsp, 8
    mov rdi, r13
    mov rsi, r12
    call parse_paren
    mov r13, rcx
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call eval
    add rsp, 8
    ret

# skip an optional "(...)" at r13 (@auth('web'))
.Lr_opt_paren:
    cmp r13, r12
    jae 1f
    cmp byte ptr [r13], '('
    jne 1f
    sub rsp, 8
    lea rdi, [r13 + 1]
    mov rsi, r12
    call parse_paren
    mov r13, rcx
    add rsp, 8
1:  ret

.Lr_done:
    add rsp, 88
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# =============================================== AOT compiled-view runtime ==
.globl av_cv_echo
av_cv_echo:
    sub rsp, 8
    call eval
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
1:  add rsp, 8
    ret

.globl av_cv_raw
av_cv_raw:
    sub rsp, 8
    call eval
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_out
1:  add rsp, 8
    ret

.globl av_cv_truthy
av_cv_truthy:
    sub rsp, 8
    call eval
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    add rsp, 8
    ret

.globl av_cv_isset
av_cv_isset:
    sub rsp, 8
    call eval
    xor ecx, ecx
    test rax, rax
    setnz cl
    mov eax, ecx
    add rsp, 8
    ret

# av_cv_can(rdi = args p, rsi = args l) -> eax (0/1)
.globl av_cv_can
av_cv_can:
    sub rsp, 40
    mov rdx, rsp
    mov ecx, 2
    call eval_list
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 24]
    call av_allows
    add rsp, 40
    ret

# av_cv_error(rdi = field expr p, rsi = field expr l) -> eax (1 if error set)
.globl av_cv_error
av_cv_error:
    sub rsp, 8
    call eval
    mov rdi, rax
    mov rsi, rdx
    call errors_get
    test rax, rax
    jz 1f
    mov rsi, rax
    cstr rdi, "message"
    call av_view_with
    mov eax, 1
    add rsp, 8
    ret
1:  xor eax, eax
    add rsp, 8
    ret

# av_cv_loop_begin(rdi = coll name p, rsi = coll name l) -> rax = stmt (or 0)
.globl av_cv_loop_begin
av_cv_loop_begin:
    push rbx
    push r12
    sub rsp, 8
    call find_collection
    test rax, rax
    jz 8f
    mov r12, rax
    mov rdi, rax
    call coll_prepare
    mov rbx, rax
    mov rcx, [rip + loop_n]
    cmp rcx, MAX_LOOPS
    jae 7f
    shl rcx, 5
    lea rdx, [rip + loops]
    add rdx, rcx
    mov [rdx], rbx
    mov [rdx + 8], r12
    mov qword ptr [rdx + 16], 0
    mov qword ptr [rdx + 24], -1
    inc qword ptr [rip + loop_n]
    mov rax, rbx
    jmp 9f
7:  mov rdi, rbx
    call sqlite3_finalize@PLT
8:  xor eax, eax
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# av_cv_loop_next(rdi = stmt) -> eax (1 = row, 0 = done)
.globl av_cv_loop_next
av_cv_loop_next:
    sub rsp, 8
    call sqlite3_step@PLT
    cmp eax, SQLITE_ROW
    jne 1f
    mov rax, [rip + loop_n]
    dec rax
    shl rax, 5
    lea rcx, [rip + loops]
    inc qword ptr [rcx + rax + 16]
    mov eax, 1
    add rsp, 8
    ret
1:  xor eax, eax
    add rsp, 8
    ret

# av_cv_loop_end(rdi = stmt)
.globl av_cv_loop_end
av_cv_loop_end:
    sub rsp, 8
    dec qword ptr [rip + loop_n]
    call sqlite3_finalize@PLT
    add rsp, 8
    ret

# av_cv_section_fn(rdi = name p, rsi = name l, rdx = fn ptr)
.globl av_cv_section_fn
av_cv_section_fn:
    xor ecx, ecx
    mov r8d, 2
    jmp section_add

# av_cv_section_expr(rdi = name p, rsi = name l, rdx = expr p, rcx = expr l)
.globl av_cv_section_expr
av_cv_section_expr:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rdx
    mov rsi, rcx
    call eval
    test rax, rax
    jnz 1f
    lea rax, [rip + empty_str]
    xor edx, edx
1:  mov rdi, rbx
    mov rsi, r12
    mov rcx, rdx
    mov rdx, rax
    mov r8d, 1
    call section_add
    add rsp, 8
    pop r12
    pop rbx
    ret

# av_cv_yield(rdi = args p, rsi = args l)
.globl av_cv_yield
av_cv_yield:
    push rbx
    sub rsp, 48
    mov rdx, rsp
    mov ecx, 2
    call eval_list
    mov rbx, rax
    mov rdi, [rsp]
    test rdi, rdi
    jz 9f
    mov rsi, [rsp + 8]
    call section_find
    test rax, rax
    jz 1f
    mov rdi, [rax + 16]
    mov rsi, [rax + 24]
    cmp qword ptr [rax + 32], 2
    je 3f
    cmp qword ptr [rax + 32], 0
    jne 2f
    call render
    jmp 9f
3:  call rdi
    jmp 9f
2:  call av_out_html
    jmp 9f
1:  cmp rbx, 2
    jb 9f
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    test rdi, rdi
    jz 9f
    call av_out_html
9:  add rsp, 48
    pop rbx
    ret

# av_cv_include(rdi = expr p, rsi = expr l)
.globl av_cv_include
av_cv_include:
    push rbx
    push r12
    sub rsp, 8
    call eval
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    call av_view_try
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# av_cv_extends(rdi = expr p, rsi = expr l)
.globl av_cv_extends
av_cv_extends:
    jmp av_cv_include

.globl av_cv_csrf
av_cv_csrf:
    sub rsp, 8
    cstr rdi, "<input type=\"hidden\" name=\"_token\" value=\""
    call av_out_cstr
    call av_csrf_token
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
    cstr rdi, "\">"
    call av_out_cstr
    add rsp, 8
    ret

.globl av_cv_method
av_cv_method:
    push rbx
    push r12
    sub rsp, 8
    call eval
    mov rbx, rax
    mov r12, rdx
    cstr rdi, "<input type=\"hidden\" name=\"_method\" value=\""
    call av_out_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_out_html
    cstr rdi, "\">"
    call av_out_cstr
    add rsp, 8
    pop r12
    pop rbx
    ret

.globl av_cv_lang
av_cv_lang:
    sub rsp, 8
    call eval
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_trans
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
1:  add rsp, 8
    ret

.globl av_cv_json
av_cv_json:
    sub rsp, 8
    call eval
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_out_json_str
    add rsp, 8
    ret
1:  cstr rdi, "null"
    call av_out_cstr
    add rsp, 8
    ret

# av_cv_attr(rdi = expr p, rsi = expr l, rdx = attr cstr)
.globl av_cv_attr
av_cv_attr:
    push rbx
    mov rbx, rdx
    call eval
    mov rdi, rax
    mov rsi, rdx
    call truthy_val
    test eax, eax
    jz 1f
    mov rdi, rbx
    call av_out_cstr
1:  pop rbx
    ret
