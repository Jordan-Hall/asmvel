# ============================================================================
#  fs.s - filesystem helpers and the "public" storage disk
#  (Laravel's File / Storage facades: put, delete, exists, url, storage:link)
# ============================================================================
.include "asmvel.inc"

.text
# rax = 0 ok / -1  <- av_write_file(rdi = path C string, rsi = p, rdx = len)
# Writes to "<path>.tmp" and renames it over the target, so readers never see
# a partly written file.
.globl av_write_file
av_write_file:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r14, rdi
    mov r12, rsi
    mov r13, rdx
    call av_sb_reset
    mov rdi, r14
    call av_sb_cstr
    cstr rdi, ".tmp"
    call av_sb_cstr
    call av_sb_finish
    mov r15, rax
    mov eax, SYS_open
    mov rdi, r15
    mov esi, O_WRONLY | O_CREAT | O_TRUNC
    mov edx, 0644
    syscall
    test rax, rax
    js 8f
    mov rbx, rax
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call av_write_all
    mov r12, rax
    mov eax, SYS_close
    mov rdi, rbx
    syscall
    test r12, r12
    jnz 7f
    mov eax, SYS_rename
    mov rdi, r15
    mov rsi, r14
    syscall
    test rax, rax
    jnz 7f
    xor eax, eax
    jmp 9f
7:  mov eax, SYS_unlink
    mov rdi, r15
    syscall
8:  mov rax, -1
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if path (C string) exists
.globl av_file_exists
av_file_exists:
    mov eax, SYS_access
    xor esi, esi
    syscall
    test rax, rax
    sete al
    movzx eax, al
    ret

# rax = 0 ok / -errno  <- av_unlink(rdi = path C string)
.globl av_unlink
av_unlink:
    mov eax, SYS_unlink
    syscall
    ret

# mkdir -p for C string rdi (mode 0755). rax = 0 ok / -1
.globl av_mkdir_p
av_mkdir_p:
mkdir_p_impl:
    push rbx
    push r12
    push r13
    mov r12, rdi
    call av_strlen
    mov rsi, rax
    mov rdi, r12
    call av_dup                       # writable copy
    mov rbx, rax
    mov r13, rdx
    mov r12d, 1                       # skip a leading '/'
1:  cmp r12, r13
    ja 8f
    je 2f
    cmp byte ptr [rbx + r12], '/'
    jne 3f
2:  mov cl, [rbx + r12]
    mov byte ptr [rbx + r12], 0
    push rcx
    sub rsp, 8
    mov eax, SYS_mkdir
    mov rdi, rbx
    mov esi, 0755
    syscall
    add rsp, 8
    pop rcx
    mov [rbx + r12], cl
3:  inc r12
    jmp 1b
8:  mov eax, SYS_access
    mov rdi, rbx
    xor esi, esi
    syscall
    test rax, rax
    jz 9f
    mov rax, -1
9:  pop r13
    pop r12
    pop rbx
    ret

# ---------------------------------------------------------------- storage --
# rax = 1 if the relative storage path (rdi,rsi) is safe: not empty, no
# leading '/', no ".." segment, no NUL
.globl av_safe_path
av_safe_path:
    xor eax, eax
    test rsi, rsi
    jz 9f
    cmp byte ptr [rdi], '/'
    je 9f
    xor ecx, ecx
1:  cmp rcx, rsi
    jae 8f
    movzx edx, byte ptr [rdi + rcx]
    test edx, edx
    jz 9f
    cmp edx, '.'
    jne 2f
    lea r8, [rcx + 1]
    cmp r8, rsi
    jae 2f
    cmp byte ptr [rdi + r8], '.'
    jne 2f
    test rcx, rcx                     # ".." must start a segment...
    jz 9f
    cmp byte ptr [rdi + rcx - 1], '/'
    je 9f
2:  inc rcx
    jmp 1b
8:  mov eax, 1
9:  ret

# (rax,rdx) = "storage/app/public/<rel>" as a C string
disk_path:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    cstr rdi, "storage/app/public/"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

# Store an uploaded file (multipart part rsi) in directory rdi (C string, e.g.
# "avatars") of the public disk under a random 40-char name, keeping a
# extension guessed from the content. (rax,rdx) = relative path, or (0,0) on failure.
.globl av_storage_put
av_storage_put:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset                  # directory first: mkdir -p
    cstr rdi, "storage/app/public/"
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call mkdir_p_impl
    test rax, rax
    jnz 8f
    mov edi, 20
    call av_random_hex
    mov r13, rax                      # 40 hex chars
    call av_sb_reset
    mov rdi, rbx
    call av_sb_cstr
    mov dil, '/'
    call av_sb_char
    mov rdi, r13
    mov esi, 40
    call av_sb_mem
.weak av_guess_extension
    mov rdi, r12                      # extension from the content (hashName()),
    lea rcx, [rip + av_guess_extension]
    xor eax, eax
    test rcx, rcx
    jz 49f
    call rcx                          # so "x.html" with PNG bytes stays a .png
49: test rax, rax
    jz 5f
    mov r14, rax
    mov dil, '.'
    call av_sb_char
    mov rdi, r14
    call av_sb_cstr
5:  call av_sb_finish
    mov r13, rax
    mov r14, rdx
    mov rdi, rax
    mov rsi, rdx
    call disk_path
    mov rdi, rax
    mov rsi, [r12 + PART_DATA]
    mov rdx, [r12 + PART_DATA + 8]
    call av_write_file
    test rax, rax
    jnz 8f
    mov rax, r13
    mov rdx, r14
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 0 ok / -1  <- av_storage_put_contents(rel p rdi, l rsi, data p rdx, l rcx)
.globl av_storage_write
av_storage_write:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call av_safe_path
    test eax, eax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    mov rdi, rax
    mov rsi, r13
    mov rdx, r14
    call av_write_file
    jmp 9f
8:  mov rax, -1
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = contents of public-disk file (rdi,rsi), or (0,0)
.globl av_storage_get
av_storage_get:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_safe_path
    test eax, eax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    mov rdi, rax
    call av_read_file
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# rax = 1 if public-disk file (rdi,rsi) exists
.globl av_storage_exists
av_storage_exists:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_safe_path
    test eax, eax
    jz 9f
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    mov rdi, rax
    call av_file_exists
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Delete public-disk file (rdi,rsi). rax = 1 if it was removed
.globl av_storage_delete
av_storage_delete:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_safe_path
    test eax, eax
    jz 9f
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    mov rdi, rax
    call av_unlink
    test rax, rax
    sete al
    movzx eax, al
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# (rax,rdx) = public URL "/storage/<rel>" for (rdi,rsi)
.globl av_storage_url
av_storage_url:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    cstr rdi, "/storage/"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------------ console --
command "storage:link", cmd_storage_link, "Create the public/storage symbolic link"
cmd_storage_link:
    sub rsp, 8
    cstr rdi, "storage/app/public"
    call mkdir_p_impl
    mov eax, SYS_symlink
    cstr rdi, "../storage/app/public"
    cstr rsi, "public/storage"
    syscall
    test rax, rax
    jz 1f
    cmp rax, -17                      # EEXIST
    jne 2f
    cstr rdi, "\n   ERROR  The [public/storage] link already exists.\n\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
1:  cstr rdi, "\n   INFO  The [public/storage] link has been connected to [storage/app/public].\n\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
2:  cstr rdi, "  ERROR  Could not create public/storage.\n"
    call av_eprint_cstr
    mov eax, 1
9:  add rsp, 8
    ret
