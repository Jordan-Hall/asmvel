# ============================================================================
#  validation.s - request validation (Laravel's $request->validate())
#
#    validate "name:required|string|max:255;email:required|email|unique:users"
#
#  Fields are separated by ';', a field's rules by '|', a rule's parameters by
#  ','. On failure the response is already made and av_validate returns 0:
#    JSON clients: 422 {"message": "...", "errors": {"field": ["..."]}}
#    browsers:     errors and old input are flashed, redirect back
#  Messages are Laravel's English defaults, translated through lang/*.json
#  (key = the English template), with "validation.custom.<field>.<rule>" and
#  "validation.attributes.<field>" overrides. Apps add rules with the
#  `validation_rule` macro.
# ============================================================================
.include "asmvel.inc"

.equ MAX_ERRS, 64
.equ MAX_OLD, 32
.equ MAX_SUBS, 6
.equ K_STRING, 0
.equ K_NUMERIC, 1
.equ K_FILE, 2

.weak __start_asmvel_vrules
.weak __stop_asmvel_vrules

.bss
.balign 16
errs:     .skip MAX_ERRS * 32      # field p,l / message p,l
olds:     .skip MAX_OLD * 32       # field p,l / value p,l
subs:     .skip MAX_SUBS * 24      # name cstr, value p,l
rule_buf: .skip 32                 # parse_rule output: name p,l / param p,l
err_n:    .skip 8
old_n:    .skip 8
sub_n:    .skip 8
fld_p:    .skip 8
fld_l:    .skip 8
fld_c:    .skip 8
val_p:    .skip 8
val_l:    .skip 8
val_raw:  .skip 8
part:     .skip 8
kind:     .skip 8
rules_p:  .skip 8
rules_e:  .skip 8
hr_p:     .skip 8                  # has_rule: parameter of the match
hr_l:     .skip 8
rn_p:     .skip 8                  # current rule name
rn_l:     .skip 8
err_start: .skip 8

.section .rodata
.balign 8
d1024: .double 1024.0

.text
on_request_reset validation_reset
validation_reset:
    xor eax, eax
    mov [rip + err_n], rax
    mov [rip + old_n], rax
    ret

# ------------------------------------------------------------ rule parsing --
# Parse the next rule in [rdi, rsi) into rule_buf. rax = position after it.
# rule_buf name length is 0 when nothing is left.
parse_rule:
1:  cmp rdi, rsi
    jae 2f
    movzx eax, byte ptr [rdi]
    cmp eax, '|'
    je 11f
    cmp eax, ' '
    ja 2f
11: inc rdi
    jmp 1b
2:  lea r8, [rip + rule_buf]
    mov [r8], rdi
    mov rcx, rdi                      # token end
3:  cmp rcx, rsi
    jae 4f
    cmp byte ptr [rcx], '|'
    je 4f
    inc rcx
    jmp 3b
4:  mov rdx, rdi                      # ':' position
5:  cmp rdx, rcx
    jae 6f
    cmp byte ptr [rdx], ':'
    je 6f
    inc rdx
    jmp 5b
6:  mov rax, rdx
    sub rax, rdi
    mov [r8 + 8], rax
    cmp rdx, rcx
    jae 7f
    lea rax, [rdx + 1]
    mov [r8 + 16], rax
    mov rax, rcx
    sub rax, rdx
    dec rax
    mov [r8 + 24], rax
    jmp 8f
7:  mov [r8 + 16], rdx
    mov qword ptr [r8 + 24], 0
8:  mov rax, rcx                      # trim trailing blanks of the token
9:  cmp qword ptr [r8 + 24], 0
    jne 10f
    mov rdx, [r8 + 8]
    test rdx, rdx
    jz 10f
    mov rdi, [r8]
    cmp byte ptr [rdi + rdx - 1], ' '
    ja 10f
    dec qword ptr [r8 + 8]
    jmp 9b
10: ret

# rax = 1 if the current field has rule rdi (C string); its parameter goes to
# hr_p/hr_l
has_rule:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    mov r13, [rip + rules_p]
    mov r14, [rip + rules_e]
1:  mov rdi, r13
    mov rsi, r14
    call parse_rule
    mov r13, rax
    lea r15, [rip + rule_buf]
    mov rdx, [r15 + 8]
    test rdx, rdx
    jz 8f
    cmp rdx, r12
    jne 1b
    mov rdi, [r15]
    mov rsi, rbx
    call av_memeq
    test eax, eax
    jz 1b
    mov rax, [r15 + 16]
    mov [rip + hr_p], rax
    mov rax, [r15 + 24]
    mov [rip + hr_l], rax
    mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# --------------------------------------------------------------- messages --
# add_sub(rdi = placeholder name C string, rsi,rdx = value)
.globl av_validation_sub
av_validation_sub:
add_sub:
    mov rax, [rip + sub_n]
    cmp rax, MAX_SUBS
    jae 9f
    imul r8, rax, 24
    lea rcx, [rip + subs]
    add rcx, r8
    mov [rcx], rdi
    mov [rcx + 8], rsi
    mov [rcx + 16], rdx
    inc qword ptr [rip + sub_n]
9:  ret

# (rax,rdx) = display name of attribute (rdi,rsi): "validation.attributes.X"
# translation, else the name with '_' as ' ' (itself translated)
attr_display:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    cstr rdi, "validation.attributes."
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_trans_find
    test rax, rax
    jnz 9f
    mov rdi, rbx
    mov rsi, r12
    call av_dup
    xor ecx, ecx
1:  cmp rcx, rdx
    jae 2f
    cmp byte ptr [rax + rcx], '_'
    jne 11f
    mov byte ptr [rax + rcx], ' '
11: inc rcx
    jmp 1b
2:  mov rdi, rax
    mov rsi, rdx
    call av_trans
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Record a failure of the current rule with message template rdi (C string).
.globl av_validation_fail_msg
av_validation_fail_msg:
fail:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    call av_sb_reset                  # custom message for this field + rule?
    cstr rdi, "validation.custom."
    call av_sb_cstr
    mov rdi, [rip + fld_p]
    mov rsi, [rip + fld_l]
    call av_sb_mem
    mov dil, '.'
    call av_sb_char
    mov rdi, [rip + rn_p]
    mov rsi, [rip + rn_l]
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_trans_find
    test rax, rax
    jnz 1f
    mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_trans
1:  mov r12, rax                      # template
    mov r13, rdx
    mov rdi, [rip + fld_p]
    mov rsi, [rip + fld_l]
    call attr_display
    mov [rsp], rax
    mov [rsp + 8], rdx
    call av_sb_reset
    xor r14d, r14d
2:  cmp r14, r13
    jae 8f
    movzx eax, byte ptr [r12 + r14]
    cmp eax, ':'
    jne 7f
    lea r15, [r14 + 1]                # word end
3:  cmp r15, r13
    jae 4f
    movzx eax, byte ptr [r12 + r15]
    cmp eax, '_'
    je 31f
    sub eax, 'a'
    cmp eax, 25
    ja 4f
31: inc r15
    jmp 3b
4:  mov rdx, r15
    sub rdx, r14
    dec rdx                           # word length
    jz 7f
    lea rdi, [r12 + r14 + 1]
    cmp rdx, 9
    jne 5f
    push rdx
    push rdi
    cstr rsi, "attribute"
    call av_memeq
    pop rdi
    pop rdx
    test eax, eax
    jz 5f
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_sb_mem
    mov r14, r15
    jmp 2b
5:  mov rsi, rdx                      # look the word up in subs
    call find_sub
    test rax, rax
    jz 7f
    mov rdi, [rax + 8]
    mov rsi, [rax + 16]
    call av_sb_mem
    mov r14, r15
    jmp 2b
7:  movzx edi, byte ptr [r12 + r14]
    call av_sb_char
    inc r14
    jmp 2b
8:  call av_sb_finish
    mov rcx, [rip + err_n]
    cmp rcx, MAX_ERRS
    jae 9f
    shl rcx, 5
    lea r8, [rip + errs]
    add r8, rcx
    mov rcx, [rip + fld_p]
    mov [r8], rcx
    mov rcx, [rip + fld_l]
    mov [r8 + 8], rcx
    mov [r8 + 16], rax
    mov [r8 + 24], rdx
    inc qword ptr [rip + err_n]
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = sub entry whose name equals (rdi,rsi), or 0
find_sub:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    lea rbx, [rip + subs]
    mov r14, [rip + sub_n]
1:  test r14, r14
    jz 8f
    mov rdi, [rbx]
    call av_strlen
    cmp rax, r13
    jne 2f
    mov rdi, [rbx]
    mov rsi, r12
    mov rdx, r13
    call av_memeq
    test eax, eax
    jnz 9f
2:  add rbx, 24
    dec r14
    jmp 1b
8:  xor ebx, ebx
9:  mov rax, rbx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------ value tests --
# rax = 1 if (rdi,rsi) is numeric like PHP's is_numeric

.globl av_is_numeric
av_is_numeric:
is_numeric:
    xor eax, eax
    test rsi, rsi
    jz 9f
    xor ecx, ecx
    xor r9d, r9d
    movzx edx, byte ptr [rdi]
    cmp edx, '+'
    je 1f
    cmp edx, '-'
    jne 2f
1:  inc rcx
2:  cmp rcx, rsi
    jae 4f
    movzx edx, byte ptr [rdi + rcx]
    sub edx, '0'
    cmp edx, 9
    ja 3f
    inc rcx
    inc r9
    jmp 2b
3:  cmp byte ptr [rdi + rcx], '.'
    jne 4f
    inc rcx
31: cmp rcx, rsi
    jae 4f
    movzx edx, byte ptr [rdi + rcx]
    sub edx, '0'
    cmp edx, 9
    ja 4f
    inc rcx
    inc r9
    jmp 31b
4:  test r9, r9
    jz 9f
    cmp rcx, rsi
    jae 8f
    movzx edx, byte ptr [rdi + rcx]
    or edx, 0x20
    cmp edx, 'e'
    jne 9f
    inc rcx
    cmp rcx, rsi
    jae 9f
    movzx edx, byte ptr [rdi + rcx]
    cmp edx, '+'
    je 5f
    cmp edx, '-'
    jne 6f
5:  inc rcx
6:  xor r10d, r10d
7:  cmp rcx, rsi
    jae 71f
    movzx edx, byte ptr [rdi + rcx]
    sub edx, '0'
    cmp edx, 9
    ja 9f
    inc rcx
    inc r10
    jmp 7b
71: test r10, r10
    jz 9f
8:  mov eax, 1
9:  ret

# rax = 1 if (rdi,rsi) is an integer: [+-]?(0|[1-9][0-9]*)
is_integer:
    xor eax, eax
    test rsi, rsi
    jz 9f
    xor ecx, ecx
    movzx edx, byte ptr [rdi]
    cmp edx, '+'
    je 1f
    cmp edx, '-'
    jne 2f
1:  inc rcx
2:  cmp rcx, rsi
    jae 9f
    cmp byte ptr [rdi + rcx], '0'
    jne 3f
    lea rdx, [rcx + 1]
    cmp rdx, rsi
    sete al
    movzx eax, al
    ret
3:  movzx edx, byte ptr [rdi + rcx]
    sub edx, '0'
    cmp edx, 9
    ja 9f
    inc rcx
    cmp rcx, rsi
    jb 3b
    mov eax, 1
9:  ret

# rax = 1 if every byte of (rdi,rsi) is a digit
all_digits:
    xor eax, eax
    test rsi, rsi
    jz 9f
1:  movzx edx, byte ptr [rdi]
    sub edx, '0'
    cmp edx, 9
    ja 9f
    inc rdi
    dec rsi
    jnz 1b
    mov eax, 1
9:  ret

# xmm0 = (rdi,rsi) parsed as a double

.globl av_to_double
av_to_double:
to_double:
    sub rsp, 8
    call av_dup
    mov rdi, rax
    xor esi, esi
    call strtod@PLT
    add rsp, 8
    ret

# rax = number of UTF-8 characters in (rdi,rsi)
utf8_len:
    xor eax, eax
1:  test rsi, rsi
    jz 9f
    movzx edx, byte ptr [rdi]
    and edx, 0xC0
    cmp edx, 0x80
    je 2f
    inc rax
2:  inc rdi
    dec rsi
    jmp 1b
9:  ret

# xmm0 = the size of the value for min/max/between/size
size_of:
    sub rsp, 8
    mov rax, [rip + kind]
    cmp rax, K_FILE
    jne 1f
    xorpd xmm0, xmm0
    mov rax, [rip + part]
    test rax, rax
    jz 9f
    cvtsi2sd xmm0, qword ptr [rax + PART_DATA + 8]
    divsd xmm0, [rip + d1024]
    jmp 9f
1:  cmp rax, K_NUMERIC
    jne 2f
    mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    call is_numeric
    test eax, eax
    jz 2f
    mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    call to_double
    jmp 9f
2:  mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    call utf8_len
    cvtsi2sd xmm0, rax
9:  add rsp, 8
    ret

# rax = template for the attribute type: rdi string, rsi numeric, rdx file
pick3:
    mov rax, rdi
    mov rcx, [rip + kind]
    cmp rcx, K_NUMERIC
    cmove rax, rsi
    cmp rcx, K_FILE
    cmove rax, rdx
    ret

# rax = 1 if (rdi,rsi) is a SQL identifier [A-Za-z0-9_]+
is_ident:
    xor eax, eax
    test rsi, rsi
    jz 9f
1:  movzx edx, byte ptr [rdi]
    cmp edx, '_'
    je 2f
    lea ecx, [rdx - '0']
    cmp ecx, 9
    jbe 2f
    or edx, 0x20
    sub edx, 'a'
    cmp edx, 25
    ja 9f
2:  inc rdi
    dec rsi
    jnz 1b
    mov eax, 1
9:  ret

# (rax,rdx) = comma-separated part #rdx of (rdi,rsi), or (0,0)
nth_param:
    mov r8, rdi
    lea r9, [rdi + rsi]
1:  mov rcx, r8                       # find end of this part
2:  cmp rcx, r9
    jae 3f
    cmp byte ptr [rcx], ','
    je 3f
    inc rcx
    jmp 2b
3:  test rdx, rdx
    jz 4f
    cmp rcx, r9
    jae 8f
    lea r8, [rcx + 1]
    dec rdx
    jmp 1b
4:  mov rax, r8
    mov rdx, rcx
    sub rdx, r8
    ret
8:  xor eax, eax
    xor edx, edx
    ret

# rax = 1 if comma list (rdi,rsi) contains (rdx,rcx)
list_has:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    xor r15d, r15d
1:  mov rdi, rbx
    mov rsi, r12
    mov rdx, r15
    call nth_param
    test rax, rax
    jz 8f
    inc r15
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r13
    mov rcx, r14
    call av_streq
    test eax, eax
    jz 1b
    mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = parameter list with ", " between items (for :values)
values_text:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
1:  test r12, r12
    jz 9f
    movzx edi, byte ptr [rbx]
    call av_sb_char
    cmp byte ptr [rbx], ','
    jne 2f
    mov dil, ' '
    call av_sb_char
2:  inc rbx
    dec r12
    jmp 1b
9:  call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

# rax = C string extension detected from the file's leading bytes, or 0
# (UploadedFile::guessExtension(): from the content, never the client's name)
.globl av_guess_extension
av_guess_extension:
detect_type:
    mov rcx, [rdi + PART_DATA]
    mov rdx, [rdi + PART_DATA + 8]
    cmp rdx, 12
    jb 5f
    cmp dword ptr [rcx], 0x474E5089   # \x89PNG
    jne 1f
    cstr rax, "png"
    ret
1:  mov eax, [rcx]
    and eax, 0x00FFFFFF
    cmp eax, 0x00FFD8FF
    jne 2f
    cstr rax, "jpg"
    ret
2:  cmp dword ptr [rcx], 0x38464947   # GIF8
    jne 3f
    cstr rax, "gif"
    ret
3:  cmp dword ptr [rcx], 0x46464952   # RIFF....WEBP
    jne 4f
    cmp dword ptr [rcx + 8], 0x50424557
    jne 4f
    cstr rax, "webp"
    ret
4:  cmp word ptr [rcx], 0x4D42        # BM
    jne 41f
    cstr rax, "bmp"
    ret
41: cmp dword ptr [rcx], 0x46445025   # %PDF
    jne 42f
    cstr rax, "pdf"
    ret
42: cmp dword ptr [rcx], 0x04034B50   # PK\3\4
    jne 5f
    cstr rax, "zip"
    ret
5:  test rdx, rdx                     # plain text: no NUL / control bytes
    jz 8f
    xor r8d, r8d
6:  movzx eax, byte ptr [rcx + r8]
    cmp eax, 9
    je 7f
    cmp eax, 10
    je 7f
    cmp eax, 13
    je 7f
    cmp eax, 32
    jb 8f
    cmp eax, 127
    je 8f
7:  inc r8
    cmp r8, rdx
    jb 6b
    cstr rax, "txt"
    ret
8:  xor eax, eax
    ret

# ------------------------------------------------------------ rule bodies --
# Each rule gets its parameter in (rdi,rsi) and the value in val_p/val_l.
r_nop:
    ret

r_accepted:
    sub rsp, 8
    mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    cstr rdx, "yes,on,1,true"
    mov ecx, 13
    xchg rdi, rdx
    xchg rsi, rcx
    call list_has
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must be accepted."
    call fail
9:  add rsp, 8
    ret

r_boolean:
    sub rsp, 8
    cstr rdi, "0,1,true,false"
    mov esi, 14
    mov rdx, [rip + val_p]
    mov rcx, [rip + val_l]
    call list_has
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must be true or false."
    call fail
9:  add rsp, 8
    ret

r_numeric:
    sub rsp, 8
    mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    call is_numeric
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must be a number."
    call fail
9:  add rsp, 8
    ret

r_integer:
    sub rsp, 8
    mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    call is_integer
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must be an integer."
    call fail
9:  add rsp, 8
    ret

r_digits:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_atoi
    cmp rax, [rip + val_l]
    jne 8f
    mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    call all_digits
    test eax, eax
    jnz 9f
8:  cstr rdi, "digits"
    mov rsi, rbx
    mov rdx, r12
    call add_sub
    cstr rdi, "The :attribute field must be :digits digits."
    call fail
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# shared by min / max / size: compare size with parameter, rdx = mode
# (0: size >= p, 1: size <= p, 2: size == p)
cmp_size:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call size_of
    movsd [rsp], xmm0
    mov rdi, rbx
    mov rsi, r12
    call to_double
    movsd xmm1, xmm0
    movsd xmm0, [rsp]
    xor eax, eax
    cmp r13, 1
    je 2f
    ja 3f
    ucomisd xmm0, xmm1
    jp 9f                             # NaN fails
    setae al
    jmp 9f
2:  ucomisd xmm0, xmm1
    jp 9f
    setbe al
    jmp 9f
3:  ucomisd xmm0, xmm1
    jp 9f
    sete al
9:  add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

r_min:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    xor edx, edx
    call cmp_size
    test eax, eax
    jnz 9f
    cstr rdi, "min"
    mov rsi, rbx
    mov rdx, r12
    call add_sub
    cstr rdi, "The :attribute field must be at least :min characters."
    cstr rsi, "The :attribute field must be at least :min."
    cstr rdx, "The :attribute field must be at least :min kilobytes."
    call pick3
    mov rdi, rax
    call fail
9:  add rsp, 8
    pop r12
    pop rbx
    ret

r_max:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov edx, 1
    call cmp_size
    test eax, eax
    jnz 9f
    cstr rdi, "max"
    mov rsi, rbx
    mov rdx, r12
    call add_sub
    cstr rdi, "The :attribute field must not be greater than :max characters."
    cstr rsi, "The :attribute field must not be greater than :max."
    cstr rdx, "The :attribute field must not be greater than :max kilobytes."
    call pick3
    mov rdi, rax
    call fail
9:  add rsp, 8
    pop r12
    pop rbx
    ret

r_size:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov edx, 2
    call cmp_size
    test eax, eax
    jnz 9f
    cstr rdi, "size"
    mov rsi, rbx
    mov rdx, r12
    call add_sub
    cstr rdi, "The :attribute field must be :size characters."
    cstr rsi, "The :attribute field must be :size."
    cstr rdx, "The :attribute field must be :size kilobytes."
    call pick3
    mov rdi, rax
    call fail
9:  add rsp, 8
    pop r12
    pop rbx
    ret

r_between:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    xor edx, edx
    call nth_param
    mov r13, rax
    mov r14, rdx
    mov rdi, rbx
    mov rsi, r12
    mov edx, 1
    call nth_param
    mov rbx, rax
    mov r12, rdx
    mov rdi, r13
    mov rsi, r14
    xor edx, edx
    call cmp_size
    mov r15d, eax
    mov rdi, rbx
    mov rsi, r12
    mov edx, 1
    call cmp_size
    and eax, r15d
    jnz 9f
    cstr rdi, "min"
    mov rsi, r13
    mov rdx, r14
    call add_sub
    cstr rdi, "max"
    mov rsi, rbx
    mov rdx, r12
    call add_sub
    cstr rdi, "The :attribute field must be between :min and :max characters."
    cstr rsi, "The :attribute field must be between :min and :max."
    cstr rdx, "The :attribute field must be between :min and :max kilobytes."
    call pick3
    mov rdi, rax
    call fail
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = value of another input field (C string rdi), trimmed
other_input:
    sub rsp, 8
    call av_input
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call av_trim
9:  add rsp, 8
    ret

r_confirmed:
    sub rsp, 8
    call av_sb_reset
    mov rdi, [rip + fld_p]
    mov rsi, [rip + fld_l]
    call av_sb_mem
    cstr rdi, "_confirmation"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call other_input
    mov rdi, rax
    mov rsi, rdx
    mov rdx, [rip + val_p]
    mov rcx, [rip + val_l]
    test rdi, rdi
    jz 8f
    call av_streq
    test eax, eax
    jnz 9f
8:  cstr rdi, "The :attribute field confirmation does not match."
    call fail
9:  add rsp, 8
    ret

# same:other (rdx = 1) / different:other (rdx = 0)
same_common:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_dup
    mov rdi, rax
    call other_input
    mov rdi, rax
    mov rsi, rdx
    mov rdx, [rip + val_p]
    mov rcx, [rip + val_l]
    xor eax, eax
    test rdi, rdi
    jz 1f
    call av_streq
1:  cmp eax, r13d
    je 9f
    mov rdi, rbx
    mov rsi, r12
    call attr_display
    mov rsi, rax
    cstr rdi, "other"
    call add_sub
    cstr rdi, "The :attribute field must match :other."
    test r13, r13
    jnz 2f
    cstr rdi, "The :attribute field and :other must be different."
2:  call fail
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

r_same:
    mov edx, 1
    jmp same_common
r_different:
    xor edx, edx
    jmp same_common

r_in:
    sub rsp, 8
    mov rdx, [rip + val_p]
    mov rcx, [rip + val_l]
    call list_has
    test eax, eax
    jnz 9f
    cstr rdi, "The selected :attribute is invalid."
    call fail
9:  add rsp, 8
    ret

r_not_in:
    sub rsp, 8
    mov rdx, [rip + val_p]
    mov rcx, [rip + val_l]
    call list_has
    test eax, eax
    jz 9f
    cstr rdi, "The selected :attribute is invalid."
    call fail
9:  add rsp, 8
    ret

# character-class rules: rdi = mode (0 alpha, 1 alpha_num, 2 alpha_dash)
# bytes >= 0x80 (non-ASCII letters) are accepted like \pL
class_ok:
    mov rcx, [rip + val_p]
    mov rdx, [rip + val_l]
    xor eax, eax
1:  test rdx, rdx
    jz 8f
    movzx esi, byte ptr [rcx]
    cmp esi, 0x80
    jae 2f
    mov r8d, esi
    or r8d, 0x20
    sub r8d, 'a'
    cmp r8d, 25
    jbe 2f
    test rdi, rdi
    jz 9f
    lea r8d, [rsi - '0']
    cmp r8d, 9
    jbe 2f
    cmp rdi, 2
    jne 9f
    cmp esi, '-'
    je 2f
    cmp esi, '_'
    jne 9f
2:  inc rcx
    dec rdx
    jmp 1b
8:  mov eax, 1
9:  ret

r_alpha:
    sub rsp, 8
    xor edi, edi
    call class_ok
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must only contain letters."
    call fail
9:  add rsp, 8
    ret

r_alpha_num:
    sub rsp, 8
    mov edi, 1
    call class_ok
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must only contain letters and numbers."
    call fail
9:  add rsp, 8
    ret

r_alpha_dash:
    sub rsp, 8
    mov edi, 2
    call class_ok
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must only contain letters, numbers, dashes, and underscores."
    call fail
9:  add rsp, 8
    ret

# lowercase (rdi = 0) / uppercase (rdi = 1): no letter of the other case
case_ok:
    mov rcx, [rip + val_p]
    mov rdx, [rip + val_l]
    mov r9d, 'A'
    test rdi, rdi
    jz 1f
    mov r9d, 'a'
1:  xor eax, eax
2:  test rdx, rdx
    jz 8f
    movzx esi, byte ptr [rcx]
    sub esi, r9d
    cmp esi, 25
    jbe 9f
    inc rcx
    dec rdx
    jmp 2b
8:  mov eax, 1
9:  ret

r_lowercase:
    sub rsp, 8
    xor edi, edi
    call case_ok
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must be lowercase."
    call fail
9:  add rsp, 8
    ret

r_uppercase:
    sub rsp, 8
    mov edi, 1
    call case_ok
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must be uppercase."
    call fail
9:  add rsp, 8
    ret

# rax = 1 for a plausible address: local@domain, domain labels of
# [A-Za-z0-9-] (or UTF-8), no spaces, no empty labels
email_ok:
    mov rcx, [rip + val_p]
    mov rdx, [rip + val_l]
    xor eax, eax
    xor r8d, r8d                      # '@' position + 1
    xor r9d, r9d
1:  cmp r9, rdx
    jae 2f
    movzx esi, byte ptr [rcx + r9]
    cmp esi, ' '
    jbe 9f
    cmp esi, 127
    je 9f
    cmp esi, '@'
    jne 11f
    test r8, r8
    jnz 9f
    lea r8, [r9 + 1]
11: inc r9
    jmp 1b
2:  cmp r8, 1                         # local part not empty
    jbe 9f
    cmp r8, rdx                       # domain not empty
    jae 9f
    cmp byte ptr [rcx], '.'
    je 9f
    cmp byte ptr [rcx + r8 - 2], '.'
    je 9f
    xor r9d, r9d                      # label length
    mov r10, r8
3:  cmp r10, rdx
    jae 5f
    movzx esi, byte ptr [rcx + r10]
    cmp esi, '.'
    jne 4f
    test r9, r9
    jz 9f
    xor r9d, r9d
    inc r10
    jmp 3b
4:  cmp esi, 0x80
    jae 41f
    cmp esi, '-'
    je 41f
    lea r11d, [rsi - '0']
    cmp r11d, 9
    jbe 41f
    or esi, 0x20
    sub esi, 'a'
    cmp esi, 25
    ja 9f
41: inc r9
    cmp r9, 63
    ja 9f
    inc r10
    jmp 3b
5:  test r9, r9
    jz 9f
    mov eax, 1
9:  ret

r_email:
    sub rsp, 8
    call email_ok
    test eax, eax
    jnz 9f
    cstr rdi, "The :attribute field must be a valid email address."
    call fail
9:  add rsp, 8
    ret

# http(s)/ftp URL with a host and no whitespace
r_url:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, [rip + val_p]
    mov r12, [rip + val_l]
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "://"
    call av_find
    test rax, rax
    jle 8f
    mov rcx, rax                      # scheme must be http, https or ftp
    mov rdi, rbx
    mov rsi, rax
    cstr rdx, "http"
    push rcx
    sub rsp, 8
    mov ecx, 4
    call av_streq_ci
    add rsp, 8
    pop rcx
    test eax, eax
    jnz 1f
    push rcx
    sub rsp, 8
    mov rdi, rbx
    mov rsi, rcx
    cstr rdx, "https"
    mov ecx, 5
    call av_streq_ci
    add rsp, 8
    pop rcx
    test eax, eax
    jnz 1f
    push rcx
    sub rsp, 8
    mov rdi, rbx
    mov rsi, rcx
    cstr rdx, "ftp"
    mov ecx, 3
    call av_streq_ci
    add rsp, 8
    pop rcx
    test eax, eax
    jz 8f
1:  add rcx, 3                        # host: at least one char before / ? #
    cmp rcx, r12
    jae 8f
    movzx eax, byte ptr [rbx + rcx]
    cmp eax, '/'
    je 8f
    cmp eax, '?'
    je 8f
    cmp eax, '#'
    je 8f
2:  cmp rcx, r12                      # no whitespace anywhere
    jae 9f
    cmp byte ptr [rbx + rcx], ' '
    jbe 8f
    inc rcx
    jmp 2b
8:  cstr rdi, "The :attribute field must be a valid URL."
    call fail
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# n-digit number at [rdi], rax = value or -1
num_at:
    xor eax, eax
1:  test rsi, rsi
    jz 9f
    movzx edx, byte ptr [rdi]
    sub edx, '0'
    cmp edx, 9
    ja 8f
    imul eax, eax, 10
    add eax, edx
    inc rdi
    dec rsi
    jmp 1b
8:  mov rax, -1
9:  ret

# YYYY-MM-DD, optionally followed by [T ]HH:MM[:SS][Z]
r_date:
    push rbx
    push r12
    push r13
    mov rbx, [rip + val_p]
    mov r12, [rip + val_l]
    cmp r12, 10
    jb 8f
    cmp byte ptr [rbx + 4], '-'
    jne 8f
    cmp byte ptr [rbx + 7], '-'
    jne 8f
    mov rdi, rbx
    mov esi, 4
    call num_at
    test rax, rax
    js 8f
    mov r13, rax                      # year
    lea rdi, [rbx + 5]
    mov esi, 2
    call num_at
    cmp rax, 1
    jl 8f
    cmp rax, 12
    jg 8f
    mov rcx, rax                      # days in month
    mov eax, 31
    cmp rcx, 4
    je 1f
    cmp rcx, 6
    je 1f
    cmp rcx, 9
    je 1f
    cmp rcx, 11
    jne 2f
1:  mov eax, 30
2:  cmp rcx, 2
    jne 3f
    mov eax, 28
    test r13, 3                       # leap: %4 == 0 && (%100 != 0 || %400 == 0)
    jnz 3f
    mov eax, 29
    push rax
    mov rax, r13
    xor edx, edx
    mov ecx, 100
    div rcx
    test rdx, rdx
    pop rax
    jnz 3f
    push rax
    mov rax, r13
    xor edx, edx
    mov ecx, 400
    div rcx
    test rdx, rdx
    pop rax
    jz 3f
    mov eax, 28
3:  mov r13, rax
    lea rdi, [rbx + 8]
    mov esi, 2
    call num_at
    cmp rax, 1
    jl 8f
    cmp rax, r13
    jg 8f
    cmp r12, 10
    je 9f
    movzx eax, byte ptr [rbx + 10]    # time part
    cmp eax, 'T'
    je 4f
    cmp eax, ' '
    jne 8f
4:  cmp r12, 16
    jb 8f
    cmp byte ptr [rbx + 13], ':'
    jne 8f
    lea rdi, [rbx + 11]
    mov esi, 2
    call num_at
    cmp rax, 23
    ja 8f
    lea rdi, [rbx + 14]
    mov esi, 2
    call num_at
    cmp rax, 59
    ja 8f
    mov rcx, 16
    cmp r12, 16
    je 9f
    cmp byte ptr [rbx + 16], ':'
    jne 5f
    cmp r12, 19
    jb 8f
    lea rdi, [rbx + 17]
    mov esi, 2
    call num_at
    cmp rax, 59
    ja 8f
    mov rcx, 19
5:  cmp rcx, r12
    je 9f
    lea rax, [rcx + 1]
    cmp rax, r12
    jne 8f
    cmp byte ptr [rbx + rcx], 'Z'
    je 9f
8:  cstr rdi, "The :attribute field must be a valid date."
    call fail
9:  pop r13
    pop r12
    pop rbx
    ret

r_file:
    sub rsp, 8
    cmp qword ptr [rip + part], 0
    jne 9f
    cstr rdi, "The :attribute field must be a file."
    call fail
9:  add rsp, 8
    ret

r_image:
    sub rsp, 8
    mov rdi, [rip + part]
    test rdi, rdi
    jz 8f
    call detect_type
    test rax, rax
    jz 8f
    mov rdx, rax
    mov rdi, rax
    push rdx
    sub rsp, 8
    call av_strlen
    add rsp, 8
    pop rdx
    mov rcx, rax
    cstr rdi, "jpg,png,gif,bmp,webp"
    mov esi, 20
    call list_has
    test eax, eax
    jnz 9f
8:  cstr rdi, "The :attribute field must be an image."
    call fail
9:  add rsp, 8
    ret

r_mimes:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov rdi, [rip + part]
    test rdi, rdi
    jz 8f
    call detect_type
    test rax, rax
    jz 8f
    mov r13, rax
    mov rdi, rax
    call av_strlen
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, rax
    call list_has
    test eax, eax
    jnz 9f
    mov rdi, r13                      # aliases: jpeg = jpg, csv/text = txt
    cstr rsi, "jpg"
    call c_eq
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "jpeg"
    call list_has
    test eax, eax
    jnz 9f
1:  mov rdi, r13
    cstr rsi, "txt"
    call c_eq
    test eax, eax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "csv"
    call list_has
    test eax, eax
    jnz 9f
8:  mov rdi, rbx
    mov rsi, r12
    call values_text
    mov rsi, rax
    cstr rdi, "values"
    call add_sub
    cstr rdi, "The :attribute field must be a file of type: :values."
    call fail
9:  pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if C strings rdi and rsi are equal
c_eq:
1:  mov al, [rdi]
    cmp al, [rsi]
    jne 2f
    test al, al
    jz 3f
    inc rdi
    inc rsi
    jmp 1b
2:  xor eax, eax
    ret
3:  mov eax, 1
    ret

# starts_with / ends_with: rdx = 0 start, 1 end
affix_common:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor r14d, r14d
1:  mov rdi, rbx
    mov rsi, r12
    mov rdx, r14
    call nth_param
    test rax, rax
    jz 8f
    inc r14
    mov rcx, [rip + val_l]
    cmp rdx, rcx
    ja 1b
    mov rdi, [rip + val_p]
    test r13, r13
    jz 2f
    add rdi, rcx
    sub rdi, rdx
2:  mov rsi, rax
    call av_memeq
    test eax, eax
    jz 1b
    jmp 9f
8:  mov rdi, rbx
    mov rsi, r12
    call values_text
    mov rsi, rax
    cstr rdi, "values"
    call add_sub
    cstr rdi, "The :attribute field must start with one of the following: :values."
    test r13, r13
    jz 3f
    cstr rdi, "The :attribute field must end with one of the following: :values."
3:  call fail
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

r_starts_with:
    xor edx, edx
    jmp affix_common
r_ends_with:
    mov edx, 1
    jmp affix_common

# IPv4 dotted quad, or IPv6 (hex groups and colons)
r_ip:
    mov rcx, [rip + val_p]
    mov rdx, [rip + val_l]
    xor r8d, r8d                      # dots
    xor r9d, r9d                      # colons
    mov r10, -1                       # current octet (-1 = none yet)
    xor r11d, r11d                    # digits in octet
1:  test rdx, rdx
    jz 5f
    movzx eax, byte ptr [rcx]
    cmp eax, '.'
    je 2f
    cmp eax, ':'
    je 3f
    lea esi, [rax - '0']
    cmp esi, 9
    jbe 4f
    or eax, 0x20
    sub eax, 'a'
    cmp eax, 5
    ja 8f
    mov r10, 1000                     # hex letter: only valid in IPv6
    jmp 41f
2:  test r11, r11
    jz 8f
    cmp r10, 255
    ja 8f
    inc r8
    xor r11d, r11d
    mov r10, -1
    jmp 6f
3:  inc r9
    xor r11d, r11d
    mov r10, -1
    jmp 6f
4:  cmp r10, 0
    jge 40f
    xor r10d, r10d
40: cmp r10, 1000
    jae 41f
    imul r10, r10, 10
    add r10, rsi
41: inc r11
    cmp r11, 4
    ja 8f
6:  inc rcx
    dec rdx
    jmp 1b
5:  test r9, r9
    jnz 7f
    cmp r8, 3
    jne 8f
    test r11, r11
    jz 8f
    cmp r10, 255
    ja 8f
    ret
7:  test r8, r8
    jnz 8f
    cmp r9, 2
    jb 8f
    cmp r9, 7
    ja 8f
    ret
8:  sub rsp, 8
    cstr rdi, "The :attribute field must be a valid IP address."
    call fail
    add rsp, 8
    ret

# 8-4-4-4-12 hex digits
r_uuid:
    mov rcx, [rip + val_p]
    cmp qword ptr [rip + val_l], 36
    jne 8f
    xor edx, edx
1:  cmp edx, 36
    je 9f
    movzx eax, byte ptr [rcx + rdx]
    cmp edx, 8
    je 2f
    cmp edx, 13
    je 2f
    cmp edx, 18
    je 2f
    cmp edx, 23
    je 2f
    lea esi, [rax - '0']
    cmp esi, 9
    jbe 3f
    or eax, 0x20
    sub eax, 'a'
    cmp eax, 5
    ja 8f
    jmp 3f
2:  cmp eax, '-'
    jne 8f
3:  inc edx
    jmp 1b
8:  sub rsp, 8
    cstr rdi, "The :attribute field must be a valid UUID."
    call fail
    add rsp, 8
9:  ret

# unique:table[,column[,except[,idColumn]]]  except: literal, {auth} or {param}
# exists:table[,column]
# rdx = 1 unique / 0 exists
db_rule:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                       # [rsp] binds (2 x 16), [rsp+32..] locals
    mov rbx, rdi
    mov r12, rsi
    mov r15, rdx
    xor edx, edx                      # table
    call nth_param
    mov r13, rax
    mov r14, rdx
    mov rdi, rax
    mov rsi, rdx
    call is_ident
    test eax, eax
    jz .Lbad_rule
    mov rdi, rbx                      # column (default: the field name)
    mov rsi, r12
    mov edx, 1
    call nth_param
    test rdx, rdx
    jnz 1f
    mov rax, [rip + fld_p]
    mov rdx, [rip + fld_l]
1:  mov [rsp + 32], rax
    mov [rsp + 40], rdx
    mov rdi, rax
    mov rsi, rdx
    call is_ident
    test eax, eax
    jz .Lbad_rule
    call av_sb_reset
    cstr rdi, "SELECT 1 FROM "
    call av_sb_cstr
    mov rdi, r13
    mov rsi, r14
    call av_sb_mem
    cstr rdi, " WHERE "
    call av_sb_cstr
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call av_sb_mem
    cstr rdi, " = ?"
    call av_sb_cstr
    mov rax, [rip + val_p]
    mov [rsp], rax
    mov rax, [rip + val_l]
    mov [rsp + 8], rax
    mov qword ptr [rsp + 48], 1       # bind count
    test r15, r15
    jz 5f
    mov rdi, rbx                      # unique: ignore one id?
    mov rsi, r12
    mov edx, 2
    call nth_param
    test rdx, rdx
    jz 5f
    cmp byte ptr [rax], '{'
    jne 3f
    cmp byte ptr [rax + rdx - 1], '}'
    jne 3f
    inc rax
    sub rdx, 2
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "auth"
    push rdi
    push rsi
    call av_streq
    pop rsi
    pop rdi
    test eax, eax
    jz 2f
    call av_auth_id
    jmp 3f
2:  call av_dup
    mov rdi, rax
    call av_param
3:  test rax, rax
    jz 5f
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    mov qword ptr [rsp + 48], 2
    mov rdi, rbx                      # id column (default "id")
    mov rsi, r12
    mov edx, 3
    call nth_param
    test rdx, rdx
    jnz 4f
    cstr rax, "id"
    mov edx, 2
4:  mov [rsp + 32], rax
    mov [rsp + 40], rdx
    mov rdi, rax
    mov rsi, rdx
    call is_ident
    test eax, eax
    jz .Lbad_rule
    cstr rdi, " AND "
    call av_sb_cstr
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call av_sb_mem
    cstr rdi, " IS NOT ?"
    call av_sb_cstr
5:  cstr rdi, " LIMIT 1"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, rsp
    mov rdx, [rsp + 48]
    call av_db_value
    test rax, rax
    setnz al
    movzx eax, al
    test r15, r15
    jz 6f
    test eax, eax                     # unique: a row means taken
    jz 9f
    cstr rdi, "The :attribute has already been taken."
    call fail
    jmp 9f
6:  test eax, eax                     # exists: a row is required
    jnz 9f
    cstr rdi, "The selected :attribute is invalid."
    call fail
9:  add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.Lbad_rule:
    cstr rdi, "Validation rule unique/exists needs table and column names of [A-Za-z0-9_]"
    call av_panic

r_unique:
    mov edx, 1
    jmp db_rule
r_exists:
    xor edx, edx
    jmp db_rule

# the authenticated user's password
r_current_password:
    push rbx
    sub rsp, 16
    call av_auth_id
    test rax, rax
    jz 8f
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "SELECT password FROM users WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jz 8f
    mov rbx, rax                      # hash (p, l)
    mov rcx, rdx
    mov rdx, rbx
    mov rdi, [rip + val_p]
    mov rsi, [rip + val_l]
    call av_verify_password
    test eax, eax
    jnz 9f
8:  cstr rdi, "The password is incorrect."
    call fail
9:  add rsp, 16
    pop rbx
    ret

# ------------------------------------------------------------ rule table --
validation_rule "required", r_nop
validation_rule "nullable", r_nop
validation_rule "sometimes", r_nop
validation_rule "bail", r_nop
validation_rule "string", r_nop
validation_rule "accepted", r_accepted
validation_rule "boolean", r_boolean
validation_rule "numeric", r_numeric
validation_rule "integer", r_integer
validation_rule "digits", r_digits
validation_rule "min", r_min
validation_rule "max", r_max
validation_rule "size", r_size
validation_rule "between", r_between
validation_rule "confirmed", r_confirmed
validation_rule "same", r_same
validation_rule "different", r_different
validation_rule "in", r_in
validation_rule "not_in", r_not_in
validation_rule "alpha", r_alpha
validation_rule "alpha_num", r_alpha_num
validation_rule "alpha_dash", r_alpha_dash
validation_rule "lowercase", r_lowercase
validation_rule "uppercase", r_uppercase
validation_rule "email", r_email
validation_rule "url", r_url
validation_rule "date", r_date
validation_rule "file", r_file
validation_rule "image", r_image
validation_rule "mimes", r_mimes
validation_rule "starts_with", r_starts_with
validation_rule "ends_with", r_ends_with
validation_rule "ip", r_ip
validation_rule "uuid", r_uuid
validation_rule "unique", r_unique
validation_rule "exists", r_exists
validation_rule "current_password", r_current_password

# rax = handler for rule (rdi,rsi), or 0
find_rule:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    lea rbx, [rip + __start_asmvel_vrules]
    lea r14, [rip + __stop_asmvel_vrules]
1:  cmp rbx, r14
    jae 8f
    mov rdi, [rbx]
    call av_strlen
    cmp rax, r13
    jne 2f
    mov rdi, [rbx]
    mov rsi, r12
    mov rdx, r13
    call av_memeq
    test eax, eax
    jnz 3f
2:  add rbx, 16
    jmp 1b
3:  mov rax, [rbx + 8]
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ---------------------------------------------------------------- driver ---
# (rax,rdx) = the value being validated (for app-defined rules)
.globl av_validation_value
av_validation_value:
    mov rax, [rip + val_p]
    mov rdx, [rip + val_l]
    ret

# rax = 1 if (rdi,rsi) contains "password"
is_secret:
    sub rsp, 8
    strlit rdx, rcx, "password"
    call av_find
    test rax, rax
    setns al
    movzx eax, al
    add rsp, 8
    ret

validate_field:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rax, [rip + err_n]
    mov [rip + err_start], rax
    mov rdi, [rip + fld_p]
    mov rsi, [rip + fld_l]
    call av_dup
    mov [rip + fld_c], rax
    mov rdi, rax
    call av_input
    mov [rip + val_raw], rax
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_trim
1:  mov [rip + val_p], rax
    mov [rip + val_l], rdx
    test rax, rax
    jnz 11f
    cstr rax, ""
    mov [rip + val_p], rax
11: mov rdi, [rip + fld_c]
    call av_file
    mov [rip + part], rax
    mov qword ptr [rip + kind], K_FILE
    cstr rdi, "file"
    call has_rule
    test eax, eax
    jnz 2f
    cstr rdi, "image"
    call has_rule
    test eax, eax
    jnz 2f
    cstr rdi, "mimes"
    call has_rule
    test eax, eax
    jnz 2f
    mov qword ptr [rip + kind], K_NUMERIC
    cstr rdi, "numeric"
    call has_rule
    test eax, eax
    jnz 2f
    cstr rdi, "integer"
    call has_rule
    test eax, eax
    jnz 2f
    mov qword ptr [rip + kind], K_STRING
2:  # remember old input (never passwords or files)
    cmp qword ptr [rip + val_raw], 0
    je 3f
    mov rdi, [rip + fld_p]
    mov rsi, [rip + fld_l]
    call is_secret
    test eax, eax
    jnz 3f
    mov rcx, [rip + old_n]
    cmp rcx, MAX_OLD
    jae 3f
    shl rcx, 5
    lea r8, [rip + olds]
    add r8, rcx
    mov rax, [rip + fld_p]
    mov [r8], rax
    mov rax, [rip + fld_l]
    mov [r8 + 8], rax
    mov rax, [rip + val_p]
    mov [r8 + 16], rax
    mov rax, [rip + val_l]
    mov [r8 + 24], rax
    inc qword ptr [rip + old_n]
3:  # present?
    xor ebx, ebx
    cmp qword ptr [rip + kind], K_FILE
    jne 31f
    cmp qword ptr [rip + part], 0
    setne bl
    jmp 32f
31: cmp qword ptr [rip + val_l], 0
    setne bl
32: test ebx, ebx
    jnz .Lrules
    cmp qword ptr [rip + val_raw], 0  # absent + sometimes: skip the field
    jne 33f
    cmp qword ptr [rip + part], 0
    jne 33f
    cstr rdi, "sometimes"
    call has_rule
    test eax, eax
    jnz .Ldone
33: cstr rdi, "required"
    call has_rule
    test eax, eax
    jz 34f
    cstr rax, "required"
    mov [rip + rn_p], rax
    mov qword ptr [rip + rn_l], 8
    mov qword ptr [rip + sub_n], 0
    cstr rdi, "The :attribute field is required."
    call fail
    jmp .Ldone
34: cstr rdi, "accepted"
    call has_rule
    test eax, eax
    jz .Ldone
    cstr rax, "accepted"
    mov [rip + rn_p], rax
    mov qword ptr [rip + rn_l], 8
    mov qword ptr [rip + sub_n], 0
    cstr rdi, "The :attribute field must be accepted."
    call fail
    jmp .Ldone
.Lrules:
    cstr rdi, "bail"
    call has_rule
    mov r15d, eax                     # stop at the first failure
    mov r12, [rip + rules_p]
    mov r13, [rip + rules_e]
4:  mov rdi, r12
    mov rsi, r13
    call parse_rule
    mov r12, rax
    lea r14, [rip + rule_buf]
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    test rsi, rsi
    jz .Ldone
    mov [rip + rn_p], rdi
    mov [rip + rn_l], rsi
    call find_rule
    test rax, rax
    jz .Lunknown
    mov rbx, rax
    mov rax, [rip + err_n]            # unique/exists only if nothing failed yet
    cmp rax, [rip + err_start]
    je 5f
    lea rax, [rip + r_unique]
    cmp rbx, rax
    je 4b
    lea rax, [rip + r_exists]
    cmp rbx, rax
    je 4b
5:  mov qword ptr [rip + sub_n], 0
    mov rdi, [r14 + 16]
    mov rsi, [r14 + 24]
    call rbx
    test r15d, r15d
    jz 4b
    mov rax, [rip + err_n]
    cmp rax, [rip + err_start]
    je 4b
.Ldone:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.Lunknown:
    call av_sb_reset
    cstr rdi, "Method Validator::validate"
    call av_sb_cstr
    mov rdi, [rip + rn_p]
    mov rsi, [rip + rn_l]
    call av_sb_mem
    cstr rdi, " does not exist (unknown validation rule)."
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_panic

# rax = 1 when the request passes; otherwise the error response is made and
# rax = 0.   av_validate(rdi = rules C string)
.globl av_validate
av_validate:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    call av_strlen
    lea r12, [rbx + rax]              # end
    mov qword ptr [rip + err_n], 0
    mov qword ptr [rip + old_n], 0
1:  cmp rbx, r12                      # skip separators
    jae 8f
    movzx eax, byte ptr [rbx]
    cmp eax, ';'
    je 11f
    cmp eax, ' '
    ja 2f
11: inc rbx
    jmp 1b
2:  mov r13, rbx                      # segment end
3:  cmp r13, r12
    jae 4f
    cmp byte ptr [r13], ';'
    je 4f
    inc r13
    jmp 3b
4:  mov r14, rbx                      # ':' after the field name
5:  cmp r14, r13
    jae 6f
    cmp byte ptr [r14], ':'
    je 6f
    inc r14
    jmp 5b
6:  mov rdi, rbx
    mov rsi, r14
    sub rsi, rbx
    call av_trim
    mov [rip + fld_p], rax
    mov [rip + fld_l], rdx
    lea rax, [r14 + 1]
    cmp r14, r13
    cmovae rax, r13
    mov [rip + rules_p], rax
    mov [rip + rules_e], r13
    call validate_field
    mov rbx, r13
    jmp 1b
8:  cmp qword ptr [rip + err_n], 0
    jne 9f
    mov eax, 1
    jmp 10f
9:  call fail_response
    xor eax, eax
10: pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Fail with a single message for field rdi (C string), message (rsi,rdx),
# like ValidationException::withMessages(). Old input of the last av_validate
# call is kept. rax = 0
.globl av_validation_fail
av_validation_fail:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_strlen
    lea r8, [rip + errs]
    mov [r8], rbx
    mov [r8 + 8], rax
    mov [r8 + 16], r12
    mov [r8 + 24], r13
    mov qword ptr [rip + err_n], 1
    call fail_response
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if error i (rdi) is the first one of its field
first_of_field:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    shl rdi, 5
    lea r12, [rip + errs]
    add r12, rdi                      # entry i
    xor r13d, r13d
1:  cmp r13, rbx
    jae 8f
    mov rax, r13
    shl rax, 5
    lea rcx, [rip + errs]
    add rcx, rax
    mov rdi, [rcx]
    mov rsi, [rcx + 8]
    mov rdx, [r12]
    mov rcx, [r12 + 8]
    call av_streq
    test eax, eax
    jnz 9f
    inc r13
    jmp 1b
8:  mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret
9:  xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

# JSON-escaped string (rdi,rsi) into the string builder, with quotes
.globl av_sb_json_str
av_sb_json_str:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov dil, '"'
    call av_sb_char
1:  test r12, r12
    jz 9f
    movzx edi, byte ptr [rbx]
    cmp edi, '"'
    je 2f
    cmp edi, '\\'
    je 2f
    cmp edi, 0x20
    jb 3f
    call av_sb_char
    jmp 4f
2:  push rdi
    sub rsp, 8
    mov dil, '\\'
    call av_sb_char
    add rsp, 8
    pop rdi
    call av_sb_char
    jmp 4f
3:  push rdi                          # \u00XX
    sub rsp, 8
    cstr rdi, "\\u00"
    call av_sb_cstr
    mov rax, [rsp + 8]
    shr eax, 4
    lea rcx, [rip + hexd]
    movzx edi, byte ptr [rcx + rax]
    call av_sb_char
    mov rax, [rsp + 8]
    and eax, 15
    lea rcx, [rip + hexd]
    movzx edi, byte ptr [rcx + rax]
    call av_sb_char
    add rsp, 16
4:  inc rbx
    dec r12
    jmp 1b
9:  mov dil, '"'
    call av_sb_char
    add rsp, 8
    pop r12
    pop rbx
    ret

fail_response:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call av_wants_json
    test eax, eax
    jz .Lweb
    mov edi, 422
    call av_status
    call av_out_reset
    call av_json_header
    call av_json_begin_obj
    cstr rdi, "message"
    call av_json_key
    call av_sb_reset
    mov rax, [rip + errs + 16]
    mov rdi, [rip + errs + 16]
    mov rsi, [rip + errs + 24]
    call av_sb_mem
    mov rbx, [rip + err_n]
    dec rbx
    jz 1f
    cstr rdi, " (and "
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_int
    cstr rdi, " more error)"
    cmp rbx, 1
    je 11f
    cstr rdi, " more errors)"
11: call av_sb_cstr
1:  call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_json_str
    cstr rdi, "errors"
    call av_json_key
    call av_json_begin_obj
    xor ebx, ebx
2:  cmp rbx, [rip + err_n]
    jae 5f
    mov rdi, rbx
    call first_of_field
    test eax, eax
    jz 4f
    mov r12, rbx
    shl r12, 5
    lea rax, [rip + errs]
    add r12, rax                      # first entry of this field
    mov rdi, [r12]
    mov rsi, [r12 + 8]
    call av_json_key_n
    call av_json_begin_arr
    mov r13, rbx
3:  cmp r13, [rip + err_n]
    jae 31f
    mov r14, r13
    shl r14, 5
    lea rax, [rip + errs]
    add r14, rax
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov rdx, [r12]
    mov rcx, [r12 + 8]
    call av_streq
    test eax, eax
    jz 32f
    mov rdi, [r14 + 16]
    mov rsi, [r14 + 24]
    call av_json_str
32: inc r13
    jmp 3b
31: call av_json_end_arr
4:  inc rbx
    jmp 2b
5:  call av_json_end_obj
    call av_json_end_obj
    jmp .Lfr_done
.Lweb:
    call av_sb_reset                  # _errors: {"field": "first message"}
    mov dil, '{'
    call av_sb_char
    xor ebx, ebx
    xor r15d, r15d                    # written
6:  cmp rbx, [rip + err_n]
    jae 7f
    mov rdi, rbx
    call first_of_field
    test eax, eax
    jz 61f
    test r15, r15
    jz 60f
    mov dil, ','
    call av_sb_char
60: inc r15
    mov r12, rbx
    shl r12, 5
    lea rax, [rip + errs]
    add r12, rax
    mov rdi, [r12]
    mov rsi, [r12 + 8]
    call av_sb_json_str
    mov dil, ':'
    call av_sb_char
    mov rdi, [r12 + 16]
    mov rsi, [r12 + 24]
    call av_sb_json_str
61: inc rbx
    jmp 6b
7:  mov dil, '}'
    call av_sb_char
    call av_sb_finish
    mov rsi, rax
    cstr rdi, "_errors"
    call av_flash
    call av_sb_reset                  # _old: {"field": "value"}
    mov dil, '{'
    call av_sb_char
    xor ebx, ebx
8:  cmp rbx, [rip + old_n]
    jae 81f
    test rbx, rbx
    jz 80f
    mov dil, ','
    call av_sb_char
80: mov r12, rbx
    shl r12, 5
    lea rax, [rip + olds]
    add r12, rax
    mov rdi, [r12]
    mov rsi, [r12 + 8]
    call av_sb_json_str
    mov dil, ':'
    call av_sb_char
    mov rdi, [r12 + 16]
    mov rsi, [r12 + 24]
    call av_sb_json_str
    inc rbx
    jmp 8b
81: mov dil, '}'
    call av_sb_char
    call av_sb_finish
    mov rsi, rax
    cstr rdi, "_old"
    call av_flash
    call av_previous_url
    mov rdi, rax
    mov rsi, rdx
    call av_redirect_n
.Lfr_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
hexd: .ascii "0123456789abcdef"
