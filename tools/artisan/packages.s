.include "common.inc"

.text
# find_pkg_dir(rdi = pkg_name, rsi = out_dir[PATH_MAX]) -> eax = 1 found / 0 missing
afn find_pkg_dir
    mov rbx, rdi                      # pkg_name
    mov r12, rsi                      # out_dir
    # 1) ./packages/<name>
    mov rdi, r12
    mov esi, PATH_MAX
    lit rdx, "packages/%s"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, r12
    call is_dir
    test eax, eax
    jnz 7f
    # 2) ./.asmvel/framework/packages/<name> (git-synced!)
    mov rdi, r12
    mov esi, PATH_MAX
    lit rdx, ".asmvel/framework/packages/%s"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, r12
    call is_dir
    test eax, eax
    jnz 7f
    # 3) <self_dir>/packages/<name> (monorepo sibling)
    mov rdi, r12
    mov esi, PATH_MAX
    lit rdx, "%s/packages/%s"
    lea rcx, [rip + self_dir]
    mov r8, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, r12
    call is_dir
    test eax, eax
    jnz 7f
    xor eax, eax
    aret
7:  mov eax, 1
    aret

# add_lib(rdi = lib name like "sqlite3", "z", "ssl", "crypto")
afn add_lib, 528
    mov rbx, rdi
    cmp byte ptr [rbx], 0
    je 9f
    # dedup
    xor r12d, r12d
1:  cmp r12, [rip + lib_count]
    jae 2f
    imul rax, r12, 64
    lea rdi, [rip + lib_names]
    add rdi, rax
    mov rsi, rbx
    call strcmp@PLT
    test eax, eax
    jz 9f
    inc r12
    jmp 1b
2:  mov r12, [rip + lib_count]
    cmp r12, MAX_LIBS
    jae 9f
    imul rax, r12, 64
    lea rdi, [rip + lib_names]
    add rdi, rax
    mov rsi, rbx
    call strcpy@PLT
    # resolve concrete shared library path or fallback to -l<name>
    imul r13, r12, PATH_MAX
    lea rax, [rip + lib_paths]
    add r13, rax
    lea r14, [rip + lib_pats]
3:  mov rdx, [r14]
    test rdx, rdx
    jz 4f
    mov rdi, r13
    mov esi, PATH_MAX
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, r13
    call file_exists
    test eax, eax
    jnz 5f
    add r14, 8
    jmp 3b
4:  mov rdi, r13
    mov esi, PATH_MAX
    lit rdx, "-l%s"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
5:  inc qword ptr [rip + lib_count]
9:  aret

.section .rodata
.balign 8
lib_pats:
    .quad lib_search_1, lib_search_2, lib_search_3, lib_search_4, lib_search_5, lib_search_6, 0
.text

# has_pkg(rdi = name) -> eax = 1 if already in pkg_names
afn has_pkg
    mov rbx, rdi
    xor r12d, r12d
1:  cmp r12, [rip + pkg_count]
    jae 8f
    imul rax, r12, 64
    lea rdi, [rip + pkg_names]
    add rdi, rax
    mov rsi, rbx
    call strcmp@PLT
    test eax, eax
    jz 7f
    inc r12
    jmp 1b
7:  mov eax, 1
    aret
8:  xor eax, eax
    aret

# split_and_call(rdi = str, rsi = callback) — splits on spaces/commas
afn split_and_call, 1024
    mov r12, rsi
    mov rsi, rdi
    mov rdi, rsp
    mov edx, 1000
    call strncpy@PLT
    mov byte ptr [rsp + 1000], 0
    mov rbx, rsp
1:  movzx eax, byte ptr [rbx]
    test al, al
    jz 9f
    cmp al, ' '
    je 11f
    cmp al, ','
    je 11f
    cmp al, 9
    je 11f
    cmp al, 13
    je 11f
    cmp al, 10
    je 11f
    jmp 2f
11: inc rbx
    jmp 1b
2:  mov r13, rbx
3:  movzx eax, byte ptr [rbx]
    test al, al
    jz 4f
    cmp al, ' '
    je 4f
    cmp al, ','
    je 4f
    cmp al, 9
    je 4f
    cmp al, 13
    je 4f
    cmp al, 10
    je 4f
    inc rbx
    jmp 3b
4:  mov r14b, [rbx]
    mov byte ptr [rbx], 0
    mov rdi, r13
    call r12
    test r14b, r14b
    jz 9f
    inc rbx
    jmp 1b
9:  aret

# add_pkg_recursive(rdi = pkg_name)
afn add_pkg_recursive, 1600
    # [0..511] dir_buf, [512..1023] conf_path, [1024..1535] line_local
    mov rbx, rdi
    cmp byte ptr [rbx], 0
    je 9f
    mov rdi, rbx
    call has_pkg
    test eax, eax
    jnz 9f
    mov rdi, rbx
    mov rsi, rsp
    call find_pkg_dir
    test eax, eax
    jnz 1f
    lit rdi, "Package not found (run `artisan package:sync` to fetch from git):"
    call err_msg
    mov rdi, [rip + stderr@GOTPCREL]
    mov rdi, [rdi]
    lit rsi, "  missing package: %s\n"
    mov rdx, rbx
    xor eax, eax
    call fprintf@PLT
    mov edi, 1
    call exit@PLT
1:  # Reserve slot now (guards against circular deps)
    mov r12, [rip + pkg_count]
    cmp r12, MAX_PKGS
    jae 9f
    imul rax, r12, 64
    lea rdi, [rip + pkg_names]
    add rdi, rax
    mov rsi, rbx
    call strcpy@PLT
    imul rax, r12, PATH_MAX
    lea rdi, [rip + pkg_dirs]
    add rdi, rax
    mov rsi, rsp
    call strcpy@PLT
    inc qword ptr [rip + pkg_count]
    # Remember core_inc_dir if pkg == "core"
    mov rdi, rbx
    lit rsi, "core"
    call strcmp@PLT
    test eax, eax
    jnz 2f
    lea rdi, [rip + core_inc_dir]
    mov rsi, rsp
    call strcpy@PLT
2:  # Read <dir>/package.conf for deps= and libs=
    lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "%s/package.conf"
    mov rcx, rsp
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r13, rax                      # FILE*
3:  lea rdi, [rsp + 1024]
    mov esi, 500
    mov rdx, r13
    call fgets@PLT
    test rax, rax
    jz 4f
    lea rdi, [rsp + 1024]
    call trim_inplace
    mov r14, rax
    cmp byte ptr [r14], '#'
    je 3b
    mov rdi, r14
    mov esi, '='
    call strchr@PLT
    test rax, rax
    jz 3b
    mov byte ptr [rax], 0
    lea r15, [rax + 1]
    mov rdi, r14
    call trim_inplace
    mov r14, rax
    mov rdi, r15
    call trim_inplace
    mov r15, rax
    mov rdi, r14
    lit rsi, "deps"
    call strcmp@PLT
    test eax, eax
    jnz 31f
    mov rdi, r15
    lea rsi, [rip + add_pkg_recursive]
    call split_and_call
    jmp 3b
31: mov rdi, r14
    lit rsi, "libs"
    call strcmp@PLT
    test eax, eax
    jnz 3b
    mov rdi, r15
    lea rsi, [rip + add_lib]
    call split_and_call
    jmp 3b
4:  mov rdi, r13
    call fclose@PLT
9:  aret

# Read asmvel.packages (or default packages) and resolve all packages + deps + libs
afn resolve_manifest, 528
    mov qword ptr [rip + pkg_count], 0
    mov qword ptr [rip + lib_count], 0
    lea rdi, [rip + fw_git_url]
    lea rsi, [rip + def_fw_git]
    call strcpy@PLT
    mov byte ptr [rip + core_inc_dir], 0
    lit rdi, "asmvel.packages"
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz .Lrm_default
    mov r12, rax
1:  mov rdi, rsp
    mov esi, 512
    mov rdx, r12
    call fgets@PLT
    test rax, rax
    jz 2f
    mov rdi, rsp
    call trim_inplace
    mov r13, rax
    cmp byte ptr [r13], '#'
    je 1b
    cmp byte ptr [r13], 0
    je 1b
    mov rdi, r13
    mov esi, '='
    call strchr@PLT
    test rax, rax
    jz 1b
    mov byte ptr [rax], 0
    lea r14, [rax + 1]
    mov rdi, r13
    call trim_inplace
    mov r13, rax
    mov rdi, r14
    call trim_inplace
    mov r14, rax
    mov rdi, r13
    lit rsi, "framework_git"
    call strcmp@PLT
    test eax, eax
    jnz 11f
    lea rdi, [rip + fw_git_url]
    mov rsi, r14
    call strcpy@PLT
    jmp 1b
11: mov rdi, r13
    lit rsi, "packages"
    call strcmp@PLT
    test eax, eax
    jnz 1b
    mov rdi, r14
    lea rsi, [rip + add_pkg_recursive]
    call split_and_call
    jmp 1b
2:  mov rdi, r12
    call fclose@PLT
    cmp qword ptr [rip + pkg_count], 0
    jne 9f
.Lrm_default:
    lea rdi, [rip + def_pkgs]
    lea rsi, [rip + add_pkg_recursive]
    call split_and_call
9:  aret

# ------------------------------------------------------- recursive .s scan --
# collect_s_dir(rdi = dir_path)

# ======================================================== package commands ==
afn cmd_package_list, 1056
    call resolve_manifest
    lit rdi, "\n  PACKAGE        VERSION   LIBS              DESCRIPTION\n"
    xor eax, eax
    call printf@PLT
    lit rdi, "  ------------------------------------------------------------------------------\n"
    xor eax, eax
    call printf@PLT
    xor r12d, r12d
1:  cmp r12, [rip + pkg_count]
    jae 9f
    imul rbx, r12, 64
    lea rax, [rip + pkg_names]
    add rbx, rax
    imul r13, r12, PATH_MAX
    lea rax, [rip + pkg_dirs]
    add r13, rax
    # defaults: ver="1.0.0", libs="-", desc=""
    lit r14, "1.0.0"
    lit r15, "-"
    mov byte ptr [rsp + 512], 0       # desc
    mov byte ptr [rsp + 768], 0       # libs
    mov rdi, rsp
    mov esi, 512
    lit rdx, "%s/package.conf"
    mov rcx, r13
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz 4f
    mov r14, rax                      # FILE*
2:  lea rdi, [rsp + 256]
    mov esi, 250
    mov rdx, r14
    call fgets@PLT
    test rax, rax
    jz 3f
    lea rdi, [rsp + 256]
    call trim_inplace
    mov rdi, rax
    mov esi, '='
    sub rsp, 16
    mov [rsp], rax
    call strchr@PLT
    mov rcx, [rsp]
    add rsp, 16
    test rax, rax
    jz 2b
    mov byte ptr [rax], 0
    lea rdx, [rax + 1]
    sub rsp, 16
    mov [rsp], rdx
    mov rdi, rcx
    call trim_inplace
    mov rdx, [rsp]
    mov [rsp], rax
    mov rdi, rdx
    call trim_inplace
    mov rdx, rax
    mov rcx, [rsp]
    mov [rsp], rdx
    mov [rsp + 8], rcx
    mov rdi, rcx
    lit rsi, "description"
    call strcmp@PLT
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    add rsp, 16
    test eax, eax
    jnz 21f
    lea rdi, [rsp + 512]
    mov rsi, rdx
    call strcpy@PLT
    jmp 2b
21: sub rsp, 16
    mov [rsp], rdx
    mov rdi, rcx
    lit rsi, "libs"
    call strcmp@PLT
    mov rdx, [rsp]
    add rsp, 16
    test eax, eax
    jnz 2b
    cmp byte ptr [rdx], 0
    je 2b
    lea rdi, [rsp + 768]
    mov rsi, rdx
    call strcpy@PLT
    jmp 2b
3:  mov rdi, r14
    call fclose@PLT
4:  lea r8, [rsp + 768]
    cmp byte ptr [r8], 0
    jne 5f
    lit r8, "-"
5:  lit rdi, "  %-14s %-9s %-17s %s\n"
    mov rsi, rbx
    lit rdx, "1.0.0"
    mov rcx, r8
    lea r8, [rsp + 512]
    xor eax, eax
    call printf@PLT
    inc r12
    jmp 1b
9:  lit rdi, "\n"
    xor eax, eax
    call printf@PLT
    xor eax, eax
    aret

# `artisan package:sync` - clone/pull framework_git into .asmvel/framework via git
afn cmd_package_sync, 128
    # Read framework_git from asmvel.packages (don't fail if packages not present yet)
    lea rdi, [rip + fw_git_url]
    lea rsi, [rip + def_fw_git]
    call strcpy@PLT
    lit rdi, "asmvel.packages"
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz 2f
    mov r12, rax
1:  lea rdi, [rip + line_buf]
    mov esi, 2000
    mov rdx, r12
    call fgets@PLT
    test rax, rax
    jz 19f
    lea rdi, [rip + line_buf]
    call trim_inplace
    mov r13, rax
    mov rdi, r13
    lit rsi, "framework_git"
    mov edx, 13
    call strncmp@PLT
    test eax, eax
    jnz 1b
    mov rdi, r13
    mov esi, '='
    call strchr@PLT
    test rax, rax
    jz 1b
    lea rdi, [rax + 1]
    call trim_inplace
    lea rdi, [rip + fw_git_url]
    mov rsi, rax
    call strcpy@PLT
19: mov rdi, r12
    call fclose@PLT
2:  lit rdi, ".asmvel/framework/.git"
    call is_dir
    test eax, eax
    jnz 3f
    lit rdi, ".asmvel"
    call mkdir_p
    lit rax, "git"
    mov [rsp], rax
    lit rax, "clone"
    mov [rsp + 8], rax
    lit rax, "--depth"
    mov [rsp + 16], rax
    lit rax, "1"
    mov [rsp + 24], rax
    lea rax, [rip + fw_git_url]
    mov [rsp + 32], rax
    lit rax, ".asmvel/framework"
    mov [rsp + 40], rax
    mov qword ptr [rsp + 48], 0
    mov rdi, rsp
    call run_proc
    test eax, eax
    jnz 8f
    lit rdi, "Framework packages synced via git into [.asmvel/framework]."
    call info_msg
    xor eax, eax
    aret
3:  lit rax, "git"
    mov [rsp], rax
    lit rax, "-C"
    mov [rsp + 8], rax
    lit rax, ".asmvel/framework"
    mov [rsp + 16], rax
    lit rax, "pull"
    mov [rsp + 24], rax
    lit rax, "--ff-only"
    mov [rsp + 32], rax
    mov qword ptr [rsp + 40], 0
    mov rdi, rsp
    call run_proc
    test eax, eax
    jnz 8f
    lit rdi, "Framework packages updated via git."
    call info_msg
    xor eax, eax
    aret
8:  lit rdi, "git sync failed."
    call err_msg
    mov eax, 1
    aret

# Update asmvel.packages to add or remove a package: manifest_toggle(rdi = pkg, esi = 1 add / 0 remove)
afn manifest_toggle, 4096
    mov rbx, rdi                      # pkg name
    mov r12d, esi                     # add?
    call resolve_manifest
    lit rdi, "asmvel.packages"
    lit rsi, "w"
    call fopen@PLT
    test rax, rax
    jz 8f
    mov r13, rax
    mov rdi, r13
    lit rsi, "# Asmvel package manifest\nframework_git = %s\npackages ="
    lea rdx, [rip + fw_git_url]
    xor eax, eax
    call fprintf@PLT
    xor r14d, r14d
    xor r15d, r15d                    # already seen rbx?
1:  cmp r14, [rip + pkg_count]
    jae 2f
    imul rax, r14, 64
    lea rcx, [rip + pkg_names]
    add rcx, rax
    mov rdi, rcx
    mov rsi, rbx
    sub rsp, 16
    mov [rsp], rcx
    call strcmp@PLT
    mov rcx, [rsp]
    add rsp, 16
    test eax, eax
    jnz 11f
    mov r15d, 1
    test r12d, r12d
    jz 12f                            # removing -> skip
11: mov rdi, r13
    lit rsi, " %s"
    mov rdx, rcx
    xor eax, eax
    call fprintf@PLT
12: inc r14
    jmp 1b
2:  test r12d, r12d
    jz 3f
    test r15d, r15d
    jnz 3f
    mov rdi, r13
    lit rsi, " %s"
    mov rdx, rbx
    xor eax, eax
    call fprintf@PLT
3:  mov rdi, r13
    lit rsi, "\n"
    xor eax, eax
    call fprintf@PLT
    mov rdi, r13
    call fclose@PLT
    xor eax, eax
    aret
8:  mov eax, 1
    aret

# `artisan package:install <git-url> [name]`
afn cmd_package_install, 640
    cmp qword ptr [rip + g_argc], 3
    jge 1f
    lit rdi, "Usage: artisan package:install <git-url> [name]"
    call err_msg
    mov eax, 1
    aret
1:  mov rax, [rip + g_argv]
    mov rbx, [rax + 16]               # git url
    cmp qword ptr [rip + g_argc], 4
    jl 2f
    mov r12, [rax + 24]               # explicit name
    jmp 3f
2:  # derive name from basename of git URL (strip .git)
    mov rdi, rbx
    mov esi, '/'
    call strrchr@PLT
    test rax, rax
    jz 21f
    lea r12, [rax + 1]
    jmp 22f
21: mov r12, rbx
22: lea rdi, [rsp + 256]
    mov rsi, r12
    call strcpy@PLT
    lea rdi, [rsp + 256]
    call strlen@PLT
    cmp rax, 4
    jbe 23f
    lea rcx, [rsp + 256 + rax - 4]
    mov rdi, rcx
    lit rsi, ".git"
    sub rsp, 16
    mov [rsp], rcx
    call strcmp@PLT
    mov rcx, [rsp]
    add rsp, 16
    test eax, eax
    jnz 23f
    mov byte ptr [rcx], 0
23: lea r12, [rsp + 256]
3:  lit rdi, "packages"
    call mkdir_p
    mov rdi, rsp
    mov esi, 256
    lit rdx, "packages/%s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lit rax, "git"
    mov [rsp + 512], rax
    lit rax, "clone"
    mov [rsp + 520], rax
    lit rax, "--depth"
    mov [rsp + 528], rax
    lit rax, "1"
    mov [rsp + 536], rax
    mov [rsp + 544], rbx
    mov [rsp + 552], rsp
    mov qword ptr [rsp + 560], 0
    lea rdi, [rsp + 512]
    call run_proc
    test eax, eax
    jnz 8f
    mov rdi, r12
    mov esi, 1
    call manifest_toggle
    lit rdi, "Installed package via git and added to asmvel.packages."
    call info_msg
    xor eax, eax
    aret
8:  lit rdi, "git clone failed."
    call err_msg
    mov eax, 1
    aret

# `artisan package:new <name>`
afn cmd_package_new, 640
    cmp qword ptr [rip + g_argc], 3
    jge 1f
    lit rdi, "Usage: artisan package:new <name>"
    call err_msg
    mov eax, 1
    aret
1:  mov rax, [rip + g_argv]
    mov rbx, [rax + 16]
    mov rdi, rsp
    mov esi, 256
    lit rdx, "packages/%s"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call mkdir_p
    lea rdi, [rsp + 256]
    mov esi, 256
    lit rdx, "packages/%s/package.conf"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 256]
    lit rsi, "w"
    call fopen@PLT
    test rax, rax
    jz 8f
    mov r12, rax
    mov rdi, r12
    lit rsi, "name = %s\nversion = 0.1.0\ndescription = Custom Asmvel package\ndeps = core\nlibs =\n"
    mov rdx, rbx
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    call fclose@PLT
    lea rdi, [rsp + 256]
    mov esi, 256
    lit rdx, "packages/%s/%s.s"
    mov rcx, rbx
    mov r8, rbx
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 256]
    lit rsi, "w"
    call fopen@PLT
    test rax, rax
    jz 8f
    mov r12, rax
    mov rdi, r12
    lit rsi, "# packages/%s/%s.s\n.include \"asmvel.inc\"\n\naction_fn %s_init\n    xor eax, eax\nend_fn\n"
    mov rdx, rbx
    mov rcx, rbx
    mov r8, rbx
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    call fclose@PLT
    lit rdi, "Created new package under packages/."
    call info_msg
    xor eax, eax
    aret
8:  mov eax, 1
    aret

