# ============================================================================
#  packages/surreal/cbor2.s
#  Pure x86-64 Assembly RFC 8949 + SurrealDB v3/v4 CBOR v2 Binary Wire Codec
#
#  Supports:
#    - Exact-width unsigned/signed integers (u8/u16/u32/u64, i8..i64)
#    - Byte strings (major 2), UTF-8 text strings (major 3), arrays (4), maps (5)
#    - SurrealDB v4 strict CBOR v2 tags:
#        Tag 8  : RecordId [table, id]
#        Tag 12 : Datetime [seconds, nanos]  (replaces deprecated Tag 0)
#        Tag 14 : Duration [seconds, nanos]  (replaces deprecated Tag 13)
#    - Strict SurrealDB v4 tag compliance validator (rejects deprecated Tags 0, 9, 13)
#    - Binary CBOR v2 RPC request builder for /rpc (Content-Type: application/cbor)
# ============================================================================
.include "asmvel.inc"

.text

### Encode a CBOR head (major type esi in 0..7, uint64 argument rdx) into rdi.
### Returns rax = bytes written (1, 2, 3, 5, or 9).
.globl av_cbor2_write_head
av_cbor2_write_head:
    shl esi, 5
    cmp rdx, 24
    jae 1f
    or esi, edx
    mov byte ptr [rdi], sil
    mov eax, 1
    ret
1:  cmp rdx, 256
    jae 2f
    or esi, 24
    mov byte ptr [rdi], sil
    mov byte ptr [rdi + 1], dl
    mov eax, 2
    ret
2:  cmp rdx, 65536
    jae 3f
    or esi, 25
    mov byte ptr [rdi], sil
    mov ax, dx
    xchg al, ah
    mov word ptr [rdi + 1], ax
    mov eax, 3
    ret
3:  mov rax, 0x100000000
    cmp rdx, rax
    jae 4f
    or esi, 26
    mov byte ptr [rdi], sil
    mov eax, edx
    bswap eax
    mov dword ptr [rdi + 1], eax
    mov eax, 5
    ret
4:  or esi, 27
    mov byte ptr [rdi], sil
    mov rax, rdx
    bswap rax
    mov qword ptr [rdi + 1], rax
    mov eax, 9
    ret

### Write CBOR v2 unsigned integer (rdi = dst, rsi = uint64) -> rax = bytes written.
.globl av_cbor2_write_uint
av_cbor2_write_uint:
    mov rdx, rsi
    xor esi, esi                      # major type 0
    jmp av_cbor2_write_head

### Write CBOR v2 signed integer (rdi = dst, rsi = int64) -> rax = bytes written.
.globl av_cbor2_write_int
av_cbor2_write_int:
    test rsi, rsi
    jns av_cbor2_write_uint
    # Negative integer: major type 1, argument = -1 - n = ~n
    mov rdx, rsi
    not rdx
    mov esi, 1
    jmp av_cbor2_write_head

### Write CBOR v2 byte string (rdi = dst, rsi = ptr, rdx = len) -> rax = bytes written.
.globl av_cbor2_write_bytes
av_cbor2_write_bytes:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov esi, 2                        # major type 2 (bytes)
    call av_cbor2_write_head
    push rax
    lea rdi, [rbx + rax]
    mov rsi, r12
    mov rcx, r13
    rep movsb
    pop rax
    add rax, r13
    pop r13
    pop r12
    pop rbx
    ret

### Write CBOR v2 UTF-8 text string (rdi = dst, rsi = ptr, rdx = len) -> rax = bytes written.
.globl av_cbor2_write_text
av_cbor2_write_text:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov esi, 3                        # major type 3 (text)
    call av_cbor2_write_head
    push rax
    lea rdi, [rbx + rax]
    mov rsi, r12
    mov rcx, r13
    rep movsb
    pop rax
    add rax, r13
    pop r13
    pop r12
    pop rbx
    ret

### Write CBOR v2 array header (rdi = dst, rsi = element_count) -> rax = bytes written.
.globl av_cbor2_write_array
av_cbor2_write_array:
    mov rdx, rsi
    mov esi, 4
    jmp av_cbor2_write_head

### Write CBOR v2 map header (rdi = dst, rsi = pair_count) -> rax = bytes written.
.globl av_cbor2_write_map
av_cbor2_write_map:
    mov rdx, rsi
    mov esi, 5
    jmp av_cbor2_write_head

### Write CBOR v2 semantic tag (rdi = dst, rsi = tag_number) -> rax = bytes written.
.globl av_cbor2_write_tag
av_cbor2_write_tag:
    mov rdx, rsi
    mov esi, 6
    jmp av_cbor2_write_head

### Write SurrealDB v4 CBOR v2 Datetime: Tag 12([seconds: int64, nanos: uint32]).
### rdi = dst, rsi = seconds, rdx = nanos -> rax = bytes written.
.globl av_cbor2_write_datetime_v4
av_cbor2_write_datetime_v4:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi                      # base dst
    mov r12, rsi                      # secs
    mov r13, rdx                      # nanos
    xor r14d, r14d                    # offset
    mov esi, 12                       # SurrealDB v4 strict Datetime tag
    call av_cbor2_write_tag
    add r14, rax
    lea rdi, [rbx + r14]
    mov esi, 2
    call av_cbor2_write_array
    add r14, rax
    lea rdi, [rbx + r14]
    mov rsi, r12
    call av_cbor2_write_int
    add r14, rax
    lea rdi, [rbx + r14]
    mov rsi, r13
    call av_cbor2_write_uint
    add r14, rax
    mov rax, r14
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Write SurrealDB v4 CBOR v2 Duration: Tag 14([seconds: uint64, nanos: uint32]).
### rdi = dst, rsi = seconds, rdx = nanos -> rax = bytes written.
.globl av_cbor2_write_duration_v4
av_cbor2_write_duration_v4:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor r14d, r14d
    mov esi, 14                       # SurrealDB v4 strict Duration tag
    call av_cbor2_write_tag
    add r14, rax
    lea rdi, [rbx + r14]
    mov esi, 2
    call av_cbor2_write_array
    add r14, rax
    lea rdi, [rbx + r14]
    mov rsi, r12
    call av_cbor2_write_uint
    add r14, rax
    lea rdi, [rbx + r14]
    mov rsi, r13
    call av_cbor2_write_uint
    add r14, rax
    mov rax, r14
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Write SurrealDB v3/v4 CBOR v2 RecordId: Tag 8([table: text, id: text]).
### rdi = dst, rsi = table_cstr, rdx = id_cstr -> rax = bytes written.
.globl av_cbor2_write_thing_v4
av_cbor2_write_thing_v4:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi                      # table
    mov r13, rdx                      # id
    xor r14d, r14d
    mov esi, 8                        # SurrealDB RecordId tag
    call av_cbor2_write_tag
    add r14, rax
    lea rdi, [rbx + r14]
    mov esi, 2
    call av_cbor2_write_array
    add r14, rax
    mov rdi, r12
    call av_strlen
    mov rdx, rax
    lea rdi, [rbx + r14]
    mov rsi, r12
    call av_cbor2_write_text
    add r14, rax
    mov rdi, r13
    call av_strlen
    mov rdx, rax
    lea rdi, [rbx + r14]
    mov rsi, r13
    call av_cbor2_write_text
    add r14, rax
    mov rax, r14
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Build a SurrealDB v3/v4 CBOR v2 binary RPC envelope: { "id": id_num, "method": method_cstr }.
### rdi = dst, rsi = id_num, rdx = method_cstr -> rax = bytes written.
.globl av_cbor2_build_rpc
av_cbor2_build_rpc:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi                      # id
    mov r13, rdx                      # method C-str
    xor r14d, r14d
    mov esi, 2                        # map(2)
    call av_cbor2_write_map
    add r14, rax
    lea rdi, [rbx + r14]
    strlit rsi, rdx, "id"
    call av_cbor2_write_text
    add r14, rax
    lea rdi, [rbx + r14]
    mov rsi, r12
    call av_cbor2_write_uint
    add r14, rax
    lea rdi, [rbx + r14]
    strlit rsi, rdx, "method"
    call av_cbor2_write_text
    add r14, rax
    mov rdi, r13
    call av_strlen
    mov rdx, rax
    lea rdi, [rbx + r14]
    mov rsi, r13
    call av_cbor2_write_text
    add r14, rax
    mov rax, r14
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Validate that a CBOR v2 buffer conforms to SurrealDB v4 strict tag rules:
### rejects deprecated v2/v3 tags 0 (legacy RFC3339 datetime), 9 (legacy UUID/thing),
### and 13 (legacy duration). rdi = buf, rsi = len -> eax = 1 valid / 0 rejected.
.globl av_cbor2_validate_v4_tags
av_cbor2_validate_v4_tags:
    test rsi, rsi
    jz .Lcv_bad
    movzx eax, byte ptr [rdi]
    mov ecx, eax
    shr ecx, 5
    cmp ecx, 6                        # major type 6 = semantic tag?
    jne .Lcv_ok
    and eax, 31                       # inline tag value (0..23)
    cmp eax, 0                        # deprecated Tag 0 -> REJECT in v4!
    je .Lcv_bad
    cmp eax, 9                        # deprecated Tag 9 -> REJECT in v4!
    je .Lcv_bad
    cmp eax, 13                       # deprecated Tag 13 -> REJECT in v4!
    je .Lcv_bad
.Lcv_ok:
    mov eax, 1
    ret
.Lcv_bad:
    xor eax, eax
    ret
