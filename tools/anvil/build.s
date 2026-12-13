.include "common.inc"

.text
afn collect_s_dir, 544
    mov rbx, rdi
    call opendir@PLT
    test rax, rax
    jz 9f
    mov r12, rax                      # DIR*
1:  mov rdi, r12
    call readdir@PLT
    test rax, rax
    jz 8f
    lea r13, [rax + 19]               # d_name
    cmp byte ptr [r13], '.'
    jne 2f
    cmp byte ptr [r13 + 1], 0
    je 1b
    cmp byte ptr [r13 + 1], '.'
    jne 2f
    cmp byte ptr [r13 + 2], 0
    je 1b
2:  mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "%s/%s"
    mov rcx, rbx
    mov r8, r13
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call is_dir
    test eax, eax
    jz 3f
    # Skip `targets` directory during generic scan; instead load only the active target!
    mov rdi, r13
    lit rsi, "targets"
    call strcmp@PLT
    test eax, eax
    jnz 21f
    lit rdi, "ASMVEL_TARGET"
    call getenv@PLT
    test rax, rax
    jnz 201f
    lit rax, "linux-x86_64"
201: mov r8, rax
    sub rsp, 512
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "%s/targets/%s"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call is_dir
    test eax, eax
    jz 202f
    mov rdi, rsp
    call collect_s_dir
202: add rsp, 512
    jmp 1b
21: mov rdi, rsp
    call collect_s_dir
    jmp 1b
3:  mov rdi, r13
    call strlen@PLT
    cmp rax, 2
    jbe 1b
    lea rdi, [r13 + rax - 2]
    lit rsi, ".s"
    call strcmp@PLT
    test eax, eax
    jnz 1b
    mov r14, [rip + src_count]
    cmp r14, MAX_SRCS
    jae 1b
    imul rax, r14, PATH_MAX
    lea rdi, [rip + src_paths]
    add rdi, rax
    mov rsi, rsp
    call strcpy@PLT
    inc qword ptr [rip + src_count]
    jmp 1b
8:  mov rdi, r12
    call closedir@PLT
9:  aret

# Build sanitized object path: build/obj/<src with / and .. replaced>.o
# make_obj_path(rdi = src, rsi = out[PATH_MAX])
afn make_obj_path
    mov rbx, rdi
    mov r12, rsi
    mov rdi, r12
    lit rsi, "build/obj/"
    call strcpy@PLT
    add r12, 10
1:  mov al, [rbx]
    test al, al
    jz 2f
    cmp al, '/'
    je 11f
    cmp al, '.'
    je 12f
    mov [r12], al
    jmp 13f
11: mov byte ptr [r12], '_'
    jmp 13f
12: mov byte ptr [r12], '_'
13: inc rbx
    inc r12
    jmp 1b
2:  mov byte ptr [r12], '.'
    mov byte ptr [r12 + 1], 'o'
    mov byte ptr [r12 + 2], 0
    aret

# ================================================================== build ==
# cmd_build() -> eax = 0 ok / 1 fail
afn cmd_build, 640
    # [0..511] inc_path, [512..639] as_argv[8]
    call resolve_manifest
    mov qword ptr [rip + src_count], 0
    mov qword ptr [rip + rebuilt_any], 0
    # 1) Collect .s from every resolved package
    xor r12d, r12d
1:  cmp r12, [rip + pkg_count]
    jae 2f
    imul rax, r12, PATH_MAX
    lea rdi, [rip + pkg_dirs]
    add rdi, rax
    call collect_s_dir
    inc r12
    jmp 1b
2:  # 2) Collect .s from app/, routes/, and optional AOT compiled views
    lit rdi, "app"
    call collect_s_dir
    lit rdi, "routes"
    call collect_s_dir
    lit rdi, "storage/framework/views/compiled_views.s"
    call file_exists
    test eax, eax
    jz 3f
    mov r14, [rip + src_count]
    cmp r14, MAX_SRCS
    jae 3f
    imul rax, r14, PATH_MAX
    lea rdi, [rip + src_paths]
    add rdi, rax
    lit rsi, "storage/framework/views/compiled_views.s"
    call strcpy@PLT
    inc qword ptr [rip + src_count]
3:  cmp qword ptr [rip + src_count], 0
    jne 31f
    lit rdi, "No .s source files found to build."
    call err_msg
    mov eax, 1
    aret
31: lit rdi, "build/obj"
    call mkdir_p
    # mtime of asmvel.inc
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "%s/asmvel.inc"
    lea rcx, [rip + core_inc_dir]
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call file_mtime
    mov [rip + inc_mtime], rax

    # 3) Assemble changed .s -> .o
    xor r12d, r12d
4:  cmp r12, [rip + src_count]
    jae 5f
    imul r13, r12, PATH_MAX
    lea rbx, [rip + src_paths]
    add rbx, r13                      # src
    lea r14, [rip + obj_paths]
    add r14, r13                      # obj
    mov rdi, rbx
    mov rsi, r14
    call make_obj_path
    # Check mtimes
    mov rdi, r14
    call file_mtime
    mov r15, rax                      # obj mtime
    test r15, r15
    js 41f
    cmp r15, [rip + inc_mtime]
    jl 41f
    mov rdi, rbx
    call file_mtime
    cmp r15, rax
    jge 42f                           # up to date!
41: # Invoke: as -I <core_inc_dir> --fatal-warnings <src> -o <obj>
    lit rax, "as"
    mov [rsp + 512], rax
    lit rax, "-I"
    mov [rsp + 520], rax
    lea rax, [rip + core_inc_dir]
    mov [rsp + 528], rax
    lit rax, "--fatal-warnings"
    mov [rsp + 536], rax
    mov [rsp + 544], rbx
    lit rax, "-o"
    mov [rsp + 552], rax
    mov [rsp + 560], r14
    mov qword ptr [rsp + 568], 0
    lea rdi, [rsp + 512]
    call run_proc
    test eax, eax
    jz 411f
    lit rdi, "Assembly failed."
    call err_msg
    mov eax, 1
    aret
411: mov qword ptr [rip + rebuilt_any], 1
42: inc r12
    jmp 4b

5:  # 4) Link build/app if any .o rebuilt or build/app missing
    cmp qword ptr [rip + rebuilt_any], 0
    jne 51f
    lit rdi, "build/app"
    call file_exists
    test eax, eax
    jnz 6f
51: lea rbx, [rip + exec_argv]
    lit rax, "gcc"
    mov [rbx], rax
    lit rax, "-no-pie"
    mov [rbx + 8], rax
    lit rax, "-Wl,--gc-sections,--as-needed,--build-id=none,-z,noseparate-code,-s"
    mov [rbx + 16], rax
    lit rax, "-o"
    mov [rbx + 24], rax
    lit rax, "build/app"
    mov [rbx + 32], rax
    mov r12d, 5
    # If ASMVEL_DEBUG=1, omit -s so symbols stay intact
    lit rdi, "ASMVEL_DEBUG"
    call getenv@PLT
    test rax, rax
    jz 511f
    cmp byte ptr [rax], '1'
    jne 511f
    lit rax, "-Wl,--gc-sections,--as-needed,--build-id=none,-z,noseparate-code"
    mov [rbx + 16], rax
511: xor r13d, r13d
52: cmp r13, [rip + src_count]
    jae 53f
    imul rax, r13, PATH_MAX
    lea rcx, [rip + obj_paths]
    add rcx, rax
    mov [rbx + r12*8], rcx
    inc r12
    inc r13
    jmp 52b
53: xor r13d, r13d
54: cmp r13, [rip + lib_count]
    jae 55f
    imul rax, r13, PATH_MAX
    lea rcx, [rip + lib_paths]
    add rcx, rax
    mov [rbx + r12*8], rcx
    inc r12
    inc r13
    jmp 54b
55: mov qword ptr [rbx + r12*8], 0
    mov rdi, rbx
    call run_proc
    test eax, eax
    jz 6f
    lit rdi, "Link failed."
    call err_msg
    mov eax, 1
    aret
6:  xor eax, eax
    aret


# ====================================================== view:cache / clear ==
afn cmd_view_cache, 576
    # Find blade_compiler.py in <self_dir>/tools or .asmvel/framework/tools
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "%s/tools/blade_compiler.py"
    lea rcx, [rip + self_dir]
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call file_exists
    test eax, eax
    jnz 1f
    mov rdi, rsp
    lit rsi, ".asmvel/framework/tools/blade_compiler.py"
    call strcpy@PLT
    mov rdi, rsp
    call file_exists
    test eax, eax
    jz 8f
1:  lit rax, "python3"
    mov [rsp + 512], rax
    mov [rsp + 520], rsp
    lit rax, "."
    mov [rsp + 528], rax
    mov qword ptr [rsp + 536], 0
    lea rdi, [rsp + 512]
    call run_proc
    test eax, eax
    jnz 8f
    call cmd_build
    test eax, eax
    jnz 8f
    lit rdi, "Compiled Blade templates ahead of time into build/app."
    call info_msg
    xor eax, eax
    aret
8:  lit rdi, "view:cache failed."
    call err_msg
    mov eax, 1
    aret

afn cmd_view_clear
    lit rdi, "storage/framework/views/compiled_views.s"
    call unlink@PLT
    lit rdi, "build/obj/storage_framework_views_compiled_views_s.o"
    call unlink@PLT
    call cmd_build
    lit rdi, "Compiled views cleared."
    call info_msg
    xor eax, eax
    aret

