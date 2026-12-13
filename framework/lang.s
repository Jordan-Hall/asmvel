# ============================================================================
#  lang.s - localization: lang/<locale>.json translation strings
#  (Laravel's __() / trans() with JSON files, APP_LOCALE, APP_FALLBACK_LOCALE,
#  and a per-session locale)
# ============================================================================
.include "asmvel.inc"

.bss
.balign 8
loc_p:   .skip 8          # resolved locale
loc_l:   .skip 8
data_p:  .skip 8          # lang/<locale>.json
data_l:  .skip 8
fb_p:    .skip 8          # lang/<fallback>.json
fb_l:    .skip 8
loaded:  .skip 8
set_p:   .skip 8          # locale set by av_set_locale for this request
set_l:   .skip 8

.text
on_request_reset lang_reset
lang_reset:
    xor eax, eax
    mov [rip + loaded], rax
    mov [rip + set_p], rax
    mov [rip + set_l], rax
    mov [rip + loc_p], rax
    ret

# rax = 1 if (rdi,rsi) is a plausible locale name: 2-10 chars of [a-zA-Z_-]
valid_locale:
    xor eax, eax
    cmp rsi, 2
    jb 9f
    cmp rsi, 10
    ja 9f
    xor ecx, ecx
1:  movzx edx, byte ptr [rdi + rcx]
    or edx, 0x20
    lea r8d, [rdx - 'a']
    cmp r8d, 25
    jbe 2f
    cmp edx, '_' | 0x20
    je 2f
    cmp edx, '-' | 0x20
    je 2f
    ret
2:  inc rcx
    cmp rcx, rsi
    jb 1b
    mov eax, 1
9:  ret

# (rax,rdx) = current locale: av_set_locale > session "locale" > APP_LOCALE > en
.globl av_locale
av_locale:
    mov rax, [rip + loc_p]
    test rax, rax
    jz 1f
    mov rdx, [rip + loc_l]
    ret
1:  push rbx
    mov rax, [rip + set_p]
    mov rdx, [rip + set_l]
    test rax, rax
    jnz 3f
    cstr rdi, "locale"
    call av_session_get
    test rax, rax
    jz 2f
    mov rbx, rax
    mov rdi, rax
    mov rsi, rdx
    push rdx
    sub rsp, 8
    call valid_locale
    add rsp, 8
    pop rdx
    mov rcx, rax
    mov rax, rbx
    test ecx, ecx
    jnz 3f
2:  cstr rdi, "APP_LOCALE"
    cstr rsi, "en"
    call av_env_or
3:  mov [rip + loc_p], rax
    mov [rip + loc_l], rdx
    pop rbx
    ret

# Set the locale for the rest of this request: av_set_locale(rdi = p, rsi = len)
# rax = 1 if accepted
.globl av_set_locale
av_set_locale:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call valid_locale
    test eax, eax
    jz 9f
    mov rdi, rbx
    mov rsi, r12
    call av_dup
    mov [rip + set_p], rax
    mov [rip + set_l], rdx
    xor eax, eax
    mov [rip + loc_p], rax
    mov [rip + loaded], rax
    inc eax
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# (rax,rdx) = contents of lang/<locale (rdi,rsi)>.json or (0,0)
load_json:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    cstr rdi, "lang/"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    cstr rdi, ".json"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_read_file
    add rsp, 8
    pop r12
    pop rbx
    ret

ensure_loaded:
    cmp qword ptr [rip + loaded], 0
    jne 9f
    push rbx
    mov qword ptr [rip + loaded], 1
    call av_locale
    mov rdi, rax
    mov rsi, rdx
    call load_json
    mov [rip + data_p], rax
    mov [rip + data_l], rdx
    cstr rdi, "APP_FALLBACK_LOCALE"
    cstr rsi, "en"
    call av_env_or
    mov rdi, rax
    mov rsi, rdx
    call load_json
    mov [rip + fb_p], rax
    mov [rip + fb_l], rdx
    pop rbx
9:  ret

# (rax,rdx) = translation from nested lang/<locale>/<ns>.json for dot key "ns.subkey"
# rdi,rsi = locale, rdx,rcx = key
load_nested_trans:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov rbx, rdi                      # locale p
    mov r12, rsi                      # locale l
    mov r13, rdx                      # key p
    mov r14, rcx                      # key l
    # find first '.' in key (r13, r14)
    xor r15d, r15d
1:  cmp r15, r14
    jae 8f
    cmp byte ptr [r13 + r15], '.'
    je 2f
    inc r15
    jmp 1b
2:  test r15, r15                     # empty namespace
    jz 8f
    lea rax, [r15 + 1]
    cmp rax, r14                      # empty subkey
    jae 8f
    # validate namespace chars: [a-zA-Z0-9_-/] (no '..')
    xor ecx, ecx
3:  cmp rcx, r15
    jae 4f
    movzx eax, byte ptr [r13 + rcx]
    cmp al, '_'
    je 31f
    cmp al, '-'
    je 31f
    cmp al, '/'
    je 31f
    lea edx, [rax - '0']
    cmp edx, 9
    jbe 31f
    or eax, 0x20
    sub eax, 'a'
    cmp eax, 25
    ja 8f
31: inc rcx
    jmp 3b
4:  call av_sb_reset
    cstr rdi, "lang/"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    mov dil, '/'
    call av_sb_char
    mov rdi, r13
    mov rsi, r15
    call av_sb_mem
    cstr rdi, ".json"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_read_file
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [r13 + r15 + 1]
    mov rcx, r14
    sub rcx, r15
    dec rcx
    call av_json_get
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = translation of key (rdi,rsi), or (0,0) when no file has it
.globl av_trans_find
av_trans_find:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call ensure_loaded
    mov rdi, [rip + data_p]
    test rdi, rdi
    jz 1f
    mov rsi, [rip + data_l]
    mov rdx, rbx
    mov rcx, r12
    call av_json_get
    test rax, rax
    jnz 9f
1:  # try nested lang/<locale>/<namespace>.json
    call av_locale
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rbx
    mov rcx, r12
    call load_nested_trans
    test rax, rax
    jnz 9f
    mov rdi, [rip + fb_p]
    test rdi, rdi
    jz 2f
    mov rsi, [rip + fb_l]
    mov rdx, rbx
    mov rcx, r12
    call av_json_get
    test rax, rax
    jnz 9f
2:  # try nested lang/<fallback>/<namespace>.json
    cstr rdi, "APP_FALLBACK_LOCALE"
    cstr rsi, "en"
    call av_env_or
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rbx
    mov rcx, r12
    call load_nested_trans
    jmp 9f
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# (rax,rdx) = translation of (rdi,rsi), or the key itself (Laravel's __())
.globl av_trans
av_trans:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_trans_find
    test rax, rax
    jnz 9f
    mov rax, rbx
    mov rdx, r12
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Middleware: ?lang=xx (if listed in APP_LOCALES) is stored in the session;
# the session locale then applies to every request
.globl av_mw_locale
av_mw_locale:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    cstr rdi, "lang"
    call av_query
    test rax, rax
    jz 9f
    mov r12, rax
    mov r13, rdx
    cstr rdi, "APP_LOCALES"
    cstr rsi, "en"
    call av_env_or
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call av_list_contains
    test eax, eax
    jz 9f
    cstr rdi, "locale"
    mov rsi, r12
    mov rdx, r13
    call av_session_put
    mov rdi, r12
    mov rsi, r13
    call av_set_locale
9:  mov rax, rbx
    pop r13
    pop r12
    pop rbx
    jmp rax
