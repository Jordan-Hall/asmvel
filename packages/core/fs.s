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

.weak av_s3_put
.weak av_s3_get
.weak av_s3_exists
.weak av_s3_delete
.weak av_s3_url

# Return active disk code: 0 = public (default), 1 = local/custom root, 2 = s3, 3 = memory
storage_disk_mode:
    push rbx
    push r12
    sub rsp, 8
    mov rax, [rip + disk_active_ptr]
    test rax, rax
    jz 1f
    mov rax, [rax + DISK_MODE]
    jmp .Lsd_ret
1:  cstr rdi, "FILESYSTEM_DISK"
    call av_env
    test rdx, rdx
    jz .Lsd_pub
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "s3"
    call av_streq_cstr
    test eax, eax
    jnz .Lsd_s3
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "local"
    call av_streq_cstr
    test eax, eax
    jnz .Lsd_loc
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "memory"
    call av_streq_cstr
    test eax, eax
    jnz .Lsd_mem
.Lsd_pub:
    xor eax, eax
    jmp .Lsd_ret
.Lsd_loc:
    mov eax, 1
    jmp .Lsd_ret
.Lsd_s3:
    mov eax, 2
    jmp .Lsd_ret
.Lsd_mem:
    mov eax, 3
.Lsd_ret:
    add rsp, 8
    pop r12
    pop rbx
    ret

# In-memory virtual filesystem (FILESYSTEM_DISK=memory, 64 slots)
.equ MEMFS_SLOTS, 64
# Dynamic multi-disk registry (zero .env lock-in! 16 named local/public/memory/s3/R2 disks)
.equ DISK_MAX,      16
.equ DISK_NAME,     0                 # char[64]
.equ DISK_MODE,     64                # qword (0=public, 1=local, 2=s3, 3=memory)
.equ DISK_ROOT,     72                # char[128] (local root path or S3 bucket name)
.equ DISK_ENDPOINT, 200               # char[192] (custom S3/R2/MinIO endpoint)
.equ DISK_REGION,   392               # char[64]  (S3 region, default us-east-1)
.equ DISK_KEY,      456               # char[128] (AWS_ACCESS_KEY_ID)
.equ DISK_SECRET,   584               # char[184] (AWS_SECRET_ACCESS_KEY)
.equ DISK_SIZE,     768

.pushsection .bss
.balign 16
memfs_tab:       .skip MEMFS_SLOTS * 32     # key_p, key_l, val_p, val_l
disk_tab:        .skip DISK_MAX * DISK_SIZE
disk_count:      .skip 8
disk_active_ptr: .skip 8
.popsection

# Internal helpers for named disk table
disk_strcpy:
    test rdx, rdx
    jz 9f
    dec rdx
1:  test rdx, rdx
    jz 2f
    mov al, [rsi]
    mov [rdi], al
    test al, al
    jz 9f
    inc rdi
    inc rsi
    dec rdx
    jmp 1b
2:  mov byte ptr [rdi], 0
9:  ret

disk_streq:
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

disk_find:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
1:  cmp rbx, [rip + disk_count]
    jae 8f
    imul rax, rbx, DISK_SIZE
    lea rdi, [rip + disk_tab]
    add rdi, rax
    mov rsi, r12
    call disk_streq
    test eax, eax
    jnz 2f
    inc rbx
    jmp 1b
2:  imul rcx, rbx, DISK_SIZE
    lea rax, [rip + disk_tab]
    add rax, rcx
    jmp 9f
8:  xor eax, eax
9:  pop r12
    pop rbx
    ret

### Register (or update) a named storage disk at runtime without .env.
### rdi = name ("invoices", "tenant_r2", "tmp_mem"), rsi = driver ("local"|"public"|"s3"|"memory"),
### rdx = root directory path (for local/public) or bucket name (for s3) -> rax = 0 ok / -1 full.
.globl av_storage_register_disk
av_storage_register_disk:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi                      # name
    mov r13, rsi                      # driver
    mov r14, rdx                      # root_or_bucket
    mov rdi, r12
    call disk_find
    test rax, rax
    jnz 1f
    mov rax, [rip + disk_count]
    cmp rax, DISK_MAX
    jae 8f
    inc qword ptr [rip + disk_count]
    imul rcx, rax, DISK_SIZE
    lea rax, [rip + disk_tab]
    add rax, rcx
1:  mov rbx, rax
    lea rdi, [rbx + DISK_NAME]
    mov rsi, r12
    mov edx, 64
    call disk_strcpy
    mov qword ptr [rbx + DISK_MODE], 0
    mov rdi, r13
    cstr rsi, "local"
    call disk_streq
    test eax, eax
    jz 21f
    mov qword ptr [rbx + DISK_MODE], 1
    jmp 25f
21: mov rdi, r13
    cstr rsi, "s3"
    call disk_streq
    test eax, eax
    jz 22f
    mov qword ptr [rbx + DISK_MODE], 2
    jmp 25f
22: mov rdi, r13
    cstr rsi, "memory"
    call disk_streq
    test eax, eax
    jz 25f
    mov qword ptr [rbx + DISK_MODE], 3
25: mov byte ptr [rbx + DISK_ROOT], 0
    test r14, r14
    jz 26f
    lea rdi, [rbx + DISK_ROOT]
    mov rsi, r14
    mov edx, 128
    call disk_strcpy
26: lea rdi, [rbx + DISK_REGION]
    cstr rsi, "us-east-1"
    mov edx, 64
    call disk_strcpy
    xor eax, eax
    jmp 9f
8:  mov rax, -1
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Configure custom S3 / Cloudflare R2 / MinIO endpoint & credentials on a named disk (no .env!).
### rdi = disk name, rsi = endpoint (or 0 for AWS), rdx = region (or 0), rcx = access_key, r8 = secret_key
.globl av_storage_disk_s3_config
av_storage_disk_s3_config:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rsi                      # endpoint
    mov r13, rdx                      # region
    mov r14, rcx                      # access_key
    mov r15, r8                       # secret_key
    call disk_find
    test rax, rax
    jz 8f
    mov rbx, rax
    mov byte ptr [rbx + DISK_ENDPOINT], 0
    test r12, r12
    jz 1f
    lea rdi, [rbx + DISK_ENDPOINT]
    mov rsi, r12
    mov edx, 192
    call disk_strcpy
1:  test r13, r13
    jz 2f
    lea rdi, [rbx + DISK_REGION]
    mov rsi, r13
    mov edx, 64
    call disk_strcpy
2:  test r14, r14
    jz 3f
    lea rdi, [rbx + DISK_KEY]
    mov rsi, r14
    mov edx, 128
    call disk_strcpy
3:  test r15, r15
    jz 4f
    lea rdi, [rbx + DISK_SECRET]
    mov rsi, r15
    mov edx, 184
    call disk_strcpy
4:  xor eax, eax
    jmp 9f
8:  mov rax, -1
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Switch active storage disk by registered name (or "default" for .env) -> rax = 0 ok / -1 not found.
.globl av_storage_use_disk
av_storage_use_disk:
    push rbx
    mov rbx, rdi
    cstr rsi, "default"
    call disk_streq
    test eax, eax
    jz 1f
    mov qword ptr [rip + disk_active_ptr], 0
    xor eax, eax
    pop rbx
    ret
1:  mov rdi, rbx
    call disk_find
    test rax, rax
    jz 8f
    mov [rip + disk_active_ptr], rax
    xor eax, eax
    pop rbx
    ret
8:  mov rax, -1
    pop rbx
    ret

### Return pointer to active registered disk struct, or 0 when using .env default.
.globl av_storage_active_disk
av_storage_active_disk:
    mov rax, [rip + disk_active_ptr]
    ret

# (rax,rdx) = "<root>/<rel>" as a C string (respects active registered disk, FILESYSTEM_ROOT & FILESYSTEM_DISK)
disk_path:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    mov rax, [rip + disk_active_ptr]
    test rax, rax
    jz 0f
    lea rdi, [rax + DISK_ROOT]
    cmp byte ptr [rdi], 0
    je 0f
    call av_sb_cstr
    mov dil, '/'
    call av_sb_char
    jmp 3f
0:  cstr rdi, "FILESYSTEM_ROOT"
    call av_env
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    mov dil, '/'
    call av_sb_char
    jmp 3f
1:  call storage_disk_mode
    cmp eax, 1
    jne 2f
    cstr rdi, "storage/app/private/"
    call av_sb_cstr
    jmp 3f
2:  cstr rdi, "storage/app/public/"
    call av_sb_cstr
3:  mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

# Ensure parent directories exist for full path C string rdi
ensure_parent_dir:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    call av_strlen
    mov r12, rax
1:  test r12, r12
    jz 9f
    dec r12
    cmp byte ptr [rbx + r12], '/'
    jne 1b
    test r12, r12
    jz 9f
    mov rdi, rbx
    mov rsi, r12
    call av_dup
    mov rdi, rax
    call mkdir_p_impl
9:  add rsp, 8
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
    mov rdi, r13
    mov rsi, r14
    mov rdx, [r12 + PART_DATA]
    mov rcx, [r12 + PART_DATA + 8]
    call av_storage_write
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

# rax = 0 ok / -1  <- av_storage_write(rel p rdi, l rsi, data p rdx, l rcx)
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
    call storage_disk_mode
    cmp eax, 2                        # s3
    je .Lsw_s3
    cmp eax, 3                        # memory
    je .Lsw_mem
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    push rax
    mov rdi, rax
    call ensure_parent_dir
    pop rdi
    mov rsi, r13
    mov rdx, r14
    call av_write_file
    jmp 9f
.Lsw_s3:
    mov rax, [rip + av_s3_put@GOTPCREL]
    test rax, rax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call rax
    jmp 9f
.Lsw_mem:
    # Store (key, val) copy in memfs_tab
    lea r8, [rip + memfs_tab]
    xor r9d, r9d
    xor r10d, r10d
.Lswm_f:
    cmp r9, MEMFS_SLOTS
    jae .Lswm_ins
    mov rdi, [r8]
    test rdi, rdi
    jz 11f
    push r8
    push r9
    push r10
    mov rsi, [r8 + 8]
    mov rdx, rbx
    mov rcx, r12
    call av_streq
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .Lswm_set
    jmp 12f
11: test r10, r10
    jnz 12f
    mov r10, r8
12: add r8, 32
    inc r9
    jmp .Lswm_f
.Lswm_ins:
    test r10, r10
    jz 8f
    mov r8, r10
.Lswm_set:
    push r8
    mov rdi, rbx
    mov rsi, r12
    call av_dup
    pop r8
    mov [r8], rax
    mov [r8 + 8], rdx
    push r8
    mov rdi, r13
    mov rsi, r14
    call av_dup
    pop r8
    mov [r8 + 16], rax
    mov [r8 + 24], rdx
    xor eax, eax
    jmp 9f
8:  mov rax, -1
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = contents of active disk file (rdi,rsi), or (0,0)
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
    call storage_disk_mode
    cmp eax, 2
    je .Lsg_s3
    cmp eax, 3
    je .Lsg_mem
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    mov rdi, rax
    call av_read_file
    jmp 9f
.Lsg_s3:
    mov rax, [rip + av_s3_get@GOTPCREL]
    test rax, rax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    call rax
    jmp 9f
.Lsg_mem:
    lea r8, [rip + memfs_tab]
    xor r9d, r9d
.Lsgm_l:
    cmp r9, MEMFS_SLOTS
    jae 8f
    mov rdi, [r8]
    test rdi, rdi
    jz 13f
    push r8
    push r9
    mov rsi, [r8 + 8]
    mov rdx, rbx
    mov rcx, r12
    call av_streq
    pop r9
    pop r8
    test eax, eax
    jz 13f
    mov rax, [r8 + 16]
    mov rdx, [r8 + 24]
    jmp 9f
13: add r8, 32
    inc r9
    jmp .Lsgm_l
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# rax = 1 if file (rdi,rsi) exists on active disk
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
    call storage_disk_mode
    cmp eax, 2
    je .Lse_s3
    cmp eax, 3
    je .Lse_mem
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    mov rdi, rax
    call av_file_exists
    jmp 9f
.Lse_s3:
    mov rax, [rip + av_s3_exists@GOTPCREL]
    test rax, rax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    call rax
    jmp 9f
.Lse_mem:
    mov rdi, rbx
    mov rsi, r12
    call av_storage_get
    test rax, rax
    setnz al
    movzx eax, al
    jmp 9f
8:  xor eax, eax
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Delete file (rdi,rsi) on active disk. rax = 1 if removed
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
    call storage_disk_mode
    cmp eax, 2
    je .Lsdel_s3
    cmp eax, 3
    je .Lsdel_mem
    mov rdi, rbx
    mov rsi, r12
    call disk_path
    mov rdi, rax
    call av_unlink
    test rax, rax
    sete al
    movzx eax, al
    jmp 9f
.Lsdel_s3:
    mov rax, [rip + av_s3_delete@GOTPCREL]
    test rax, rax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    call rax
    jmp 9f
.Lsdel_mem:
    lea r8, [rip + memfs_tab]
    xor r9d, r9d
14: cmp r9, MEMFS_SLOTS
    jae 8f
    mov rdi, [r8]
    test rdi, rdi
    jz 15f
    push r8
    push r9
    mov rsi, [r8 + 8]
    mov rdx, rbx
    mov rcx, r12
    call av_streq
    pop r9
    pop r8
    test eax, eax
    jz 15f
    mov qword ptr [r8], 0
    mov eax, 1
    jmp 9f
15: add r8, 32
    inc r9
    jmp 14b
8:  xor eax, eax
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# (rax,rdx) = public URL for (rdi,rsi) ("/storage/<rel>" or S3/R2 URL)
.globl av_storage_url
av_storage_url:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call storage_disk_mode
    cmp eax, 2
    jne 1f
    mov rax, [rip + av_s3_url@GOTPCREL]
    test rax, rax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    call rax
    jmp 9f
1:  call av_sb_reset
    cstr rdi, "/storage/"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
9:  add rsp, 8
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
