# ============================================================================
#  protobuf.s - Native Protobuf v3 wire encoder & decoder (zero dependencies)
# ============================================================================
.include "asmvel.inc"

.text

# av_pb_put_varint(rdi = dst, rsi = uint64 val) -> rax = new dst
.globl av_pb_put_varint
av_pb_put_varint:
    mov rax, rdi
1:  mov rcx, rsi
    and cl, 0x7f
    shr rsi, 7
    test rsi, rsi
    jz 2f
    or cl, 0x80
    mov [rax], cl
    inc rax
    jmp 1b
2:  mov [rax], cl
    inc rax
    ret

# av_pb_put_varint_field(rdi = dst, esi = field_num, rdx = uint64 val) -> rax = new dst
.globl av_pb_put_varint_field
av_pb_put_varint_field:
    test rdx, rdx
    jz 9f                             # proto3 default 0 omitted
    push rdx
    mov eax, esi
    shl eax, 3                        # wire_type = 0 (varint)
    mov esi, eax
    call av_pb_put_varint
    pop rsi
    mov rdi, rax
    jmp av_pb_put_varint
9:  mov rax, rdi
    ret

# av_pb_put_bytes_field(rdi = dst, esi = field_num, rdx = ptr, rcx = len) -> rax = new dst
.globl av_pb_put_bytes_field
av_pb_put_bytes_field:
    test rcx, rcx
    jz 9f                             # proto3 empty bytes/string omitted
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdx                      # ptr
    mov r12, rcx                      # len
    mov eax, esi
    shl eax, 3
    or eax, 2                         # wire_type = 2 (length-delimited)
    mov esi, eax
    call av_pb_put_varint
    mov rdi, rax
    mov rsi, r12
    call av_pb_put_varint
    mov rdi, rax
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    mov rax, rdi
    add rsp, 8
    pop r12
    pop rbx
    ret
9:  mov rax, rdi
    ret

# av_pb_get_varint(rdi = ptr, rsi = end) -> rax = value, rdx = new ptr (0 on error)
.globl av_pb_get_varint
av_pb_get_varint:
    xor eax, eax
    xor ecx, ecx                      # shift
1:  cmp rdi, rsi
    jae 8f
    cmp ecx, 64
    jae 8f
    movzx r8d, byte ptr [rdi]
    inc rdi
    mov r9d, r8d
    and r9d, 0x7f
    shl r9, cl
    or rax, r9
    test r8d, 0x80
    jz 2f
    add ecx, 7
    jmp 1b
2:  mov rdx, rdi
    ret
8:  xor eax, eax
    xor edx, edx
    ret

# av_pb_next_field(rdi = ptr, rsi = end, rdx = out_info[32]) -> rax = next ptr (0 = done/err)
# out_info: [0]=field_num, [8]=wire_type, [16]=val_or_ptr, [24]=len (for wire_type=2)
.globl av_pb_next_field
av_pb_next_field:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp rbx, r12
    jae 8f
    mov rdi, rbx
    mov rsi, r12
    call av_pb_get_varint
    test rdx, rdx
    jz 8f
    mov rbx, rdx
    mov rcx, rax
    shr rcx, 3
    mov [r13], rcx                    # field_num
    and rax, 7
    mov [r13 + 8], rax                # wire_type
    cmp rax, 0
    je .Lwt0
    cmp rax, 1
    je .Lwt1
    cmp rax, 2
    je .Lwt2
    cmp rax, 5
    je .Lwt5
    jmp 8f
.Lwt0:
    mov rdi, rbx
    mov rsi, r12
    call av_pb_get_varint
    test rdx, rdx
    jz 8f
    mov [r13 + 16], rax
    mov qword ptr [r13 + 24], 0
    mov rax, rdx
    jmp 9f
.Lwt1:
    lea rax, [rbx + 8]
    cmp rax, r12
    ja 8f
    mov rcx, [rbx]
    mov [r13 + 16], rcx
    mov qword ptr [r13 + 24], 8
    jmp 9f
.Lwt2:
    mov rdi, rbx
    mov rsi, r12
    call av_pb_get_varint
    test rdx, rdx
    jz 8f
    lea rcx, [rdx + rax]
    cmp rcx, r12
    ja 8f
    mov [r13 + 16], rdx               # slice ptr
    mov [r13 + 24], rax               # slice len
    mov rax, rcx
    jmp 9f
.Lwt5:
    lea rax, [rbx + 4]
    cmp rax, r12
    ja 8f
    mov ecx, [rbx]
    mov [r13 + 16], rcx
    mov qword ptr [r13 + 24], 4
    jmp 9f
8:  xor eax, eax
9:  pop r13
    pop r12
    pop rbx
    ret
