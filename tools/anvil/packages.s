.include "common.inc"

.text
# Helper: is_remote_spec(rdi = str) -> eax = 1 if contains '/' and not starting with '/' or '.' or 'http' or 'git@'
afn is_remote_spec
    mov rbx, rdi
    cmp byte ptr [rbx], '/'
    je 8f
    cmp byte ptr [rbx], '.'
    je 8f
    mov rdi, rbx
    lit rsi, "http://"
    mov edx, 7
    call strncmp@PLT
    test eax, eax
    jz 8f
    mov rdi, rbx
    lit rsi, "https://"
    mov edx, 8
    call strncmp@PLT
    test eax, eax
    jz 8f
    mov rdi, rbx
    lit rsi, "git@"
    mov edx, 4
    call strncmp@PLT
    test eax, eax
    jz 8f
    mov rdi, rbx
    mov esi, '/'
    call strchr@PLT
    test rax, rax
    jz 8f
    mov eax, 1
    aret
8:  xor eax, eax
    aret

# Clone direct host/owner/repo[@ref] into .asmvel/pkg/<host/owner/repo> -> eax = 0 ok / 1 err
# clone_direct_pkg(rdi = spec, rsi = out_dir[PATH_MAX])
afn clone_direct_pkg, 1664
    # [0..511] base_spec, [512..767] ref_buf, [768..1279] git_url, [1280..1535] parent_dir, [1536..1631] argv
    mov rbx, rdi                      # spec
    mov r12, rsi                      # out_dir
    mov rdi, rsp
    mov rsi, rbx
    mov edx, 510
    call strncpy@PLT
    mov byte ptr [rsp + 510], 0
    mov byte ptr [rsp + 512], 0       # ref = ""
    # Split on '@' if present
    mov rdi, rsp
    mov esi, '@'
    call strchr@PLT
    test rax, rax
    jz 1f
    mov byte ptr [rax], 0
    lea rdi, [rsp + 512]
    lea rsi, [rax + 1]
    mov edx, 250
    call strncpy@PLT
    mov byte ptr [rsp + 762], 0
1:  # out_dir = ".asmvel/pkg/<base_spec>"
    mov rdi, r12
    mov esi, PATH_MAX
    lit rdx, ".asmvel/pkg/%s"
    mov rcx, rsp
    xor eax, eax
    call snprintf@PLT
    mov rdi, r12
    call is_dir
    test eax, eax
    jnz 7f                            # already cached!
    # Create parent directory of out_dir
    lea rdi, [rsp + 1280]
    mov rsi, r12
    call safe_strcpy
    lea rdi, [rsp + 1280]
    mov esi, '/'
    call strrchr@PLT
    test rax, rax
    jz 2f
    mov byte ptr [rax], 0
    lea rdi, [rsp + 1280]
    call mkdir_p
2:  # Build git URL: https://<base_spec>.git (unless .git already present)
    mov rdi, rsp
    call strlen@PLT
    cmp rax, 4
    jbe 21f
    lea rdi, [rsp + rax - 4]
    lit rsi, ".git"
    call strcmp@PLT
    test eax, eax
    jnz 21f
    lea rdi, [rsp + 768]
    mov esi, PATH_MAX
    lit rdx, "https://%s"
    mov rcx, rsp
    xor eax, eax
    call snprintf@PLT
    jmp 22f
21: lea rdi, [rsp + 768]
    mov esi, PATH_MAX
    lit rdx, "https://%s.git"
    mov rcx, rsp
    xor eax, eax
    call snprintf@PLT
22: # git clone --depth 1 [-b <ref>] <url> <out_dir>
    lea r13, [rsp + 1536]
    lit rax, "git"
    mov [r13 + 0], rax
    lit rax, "clone"
    mov [r13 + 8], rax
    lit rax, "--depth"
    mov [r13 + 16], rax
    lit rax, "1"
    mov [r13 + 24], rax
    mov r14d, 4
    cmp byte ptr [rsp + 512], 0
    je 23f
    lit rax, "-b"
    mov [r13 + r14*8], rax
    inc r14
    lea rax, [rsp + 512]
    mov [r13 + r14*8], rax
    inc r14
23: lea rax, [rsp + 768]
    mov [r13 + r14*8], rax
    inc r14
    mov [r13 + r14*8], r12
    inc r14
    mov qword ptr [r13 + r14*8], 0
    mov rdi, r13
    call run_proc
    test eax, eax
    jnz 8f
7:  xor eax, eax
    aret
8:  mov eax, 1
    aret

# find_pkg_dir(rdi = pkg_name, rsi = out_dir[PATH_MAX]) -> eax = 1 found / 0 missing
afn find_pkg_dir
    mov rbx, rdi                      # pkg_name
    mov r12, rsi                      # out_dir
    # 0) Direct remote package spec: github.com/owner/repo[@ref] (auto-cached in .asmvel/pkg/...)
    mov rdi, rbx
    call is_remote_spec
    test eax, eax
    jz 10f
    mov rdi, rbx
    mov rsi, r12
    call clone_direct_pkg
    test eax, eax
    jz 7f
    xor eax, eax
    aret
10: # 0b) Direct local path (starts with '/' or '.')
    cmp byte ptr [rbx], '/'
    je 11f
    cmp byte ptr [rbx], '.'
    jne 12f
11: mov rdi, rbx
    call is_dir
    test eax, eax
    jz 12f
    mov rdi, r12
    mov rsi, rbx
    call safe_strcpy
    jmp 7f
12: # 1) ./packages/<name>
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
    call safe_strcpy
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
    imul rax, r12, PKG_NAME_MAX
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
    lit rdi, "Package not found (run `anvil package:sync` to fetch from git):"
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
    imul rax, r12, PKG_NAME_MAX
    lea rdi, [rip + pkg_names]
    add rdi, rax
    mov rsi, rbx
    mov edx, PKG_NAME_MAX - 1
    call strncpy@PLT
    mov byte ptr [rax + PKG_NAME_MAX - 1], 0
    imul rax, r12, PATH_MAX
    lea rdi, [rip + pkg_dirs]
    add rdi, rax
    mov rsi, rsp
    call safe_strcpy
    inc qword ptr [rip + pkg_count]
    # Remember core_inc_dir if pkg == "core"
    mov rdi, rbx
    lit rsi, "core"
    call strcmp@PLT
    test eax, eax
    jnz 2f
    lea rdi, [rip + core_inc_dir]
    mov rsi, rsp
    call safe_strcpy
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
    jz 301f
    mov rdi, r14
    lit rsi, "depends"
    call strcmp@PLT
    test eax, eax
    jnz 31f
301: mov rdi, r15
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

# Read asmvel.packages (or default packages) and resolve target, profile, packages + deps + libs
afn resolve_manifest, 640
    # [0..511] line_buf_local, [512..575] auto_pal_pkg
    mov qword ptr [rip + pkg_count], 0
    mov qword ptr [rip + lib_count], 0
    mov byte ptr [rip + g_target], 0
    mov byte ptr [rip + g_profile], 0
    lea rdi, [rip + fw_git_url]
    lea rsi, [rip + def_fw_git]
    call safe_strcpy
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
    call safe_strcpy
    jmp 1b
11: mov rdi, r13
    lit rsi, "target"
    call strcmp@PLT
    test eax, eax
    jnz 12f
    lea rdi, [rip + g_target]
    mov rsi, r14
    mov edx, 62
    call strncpy@PLT
    jmp 1b
12: mov rdi, r13
    lit rsi, "profile"
    call strcmp@PLT
    test eax, eax
    jnz 13f
    lea rdi, [rip + g_profile]
    mov rsi, r14
    mov edx, 30
    call strncpy@PLT
    jmp 1b
13: mov rdi, r13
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
    jne 7f
.Lrm_default:
    lea rdi, [rip + def_pkgs]
    lea rsi, [rip + add_pkg_recursive]
    call split_and_call
7:  # Resolve active target: CLI (--target) > ASMVEL_TARGET env > manifest target= > linux-x86_64
    cmp byte ptr [rip + g_cli_target], 0
    je 71f
    lea rdi, [rip + g_target]
    lea rsi, [rip + g_cli_target]
    call safe_strcpy
    jmp 73f
71: lit rdi, "ASMVEL_TARGET"
    call getenv@PLT
    test rax, rax
    jz 72f
    cmp byte ptr [rax], 0
    je 72f
    lea rdi, [rip + g_target]
    mov rsi, rax
    mov edx, 62
    call strncpy@PLT
    jmp 73f
72: cmp byte ptr [rip + g_target], 0
    jne 73f
    lea rdi, [rip + g_target]
    lit rsi, "linux-x86_64"
    call safe_strcpy
73: # Resolve active profile: CLI (--profile) > ASMVEL_PROFILE env > manifest profile= > release
    cmp byte ptr [rip + g_cli_profile], 0
    je 74f
    lea rdi, [rip + g_profile]
    lea rsi, [rip + g_cli_profile]
    call safe_strcpy
    jmp 76f
74: lit rdi, "ASMVEL_PROFILE"
    call getenv@PLT
    test rax, rax
    jz 75f
    cmp byte ptr [rax], 0
    je 75f
    lea rdi, [rip + g_profile]
    mov rsi, rax
    mov edx, 30
    call strncpy@PLT
    jmp 76f
75: cmp byte ptr [rip + g_profile], 0
    jne 76f
    lea rdi, [rip + g_profile]
    lit rsi, "release"
    call safe_strcpy
76: # Auto-select target package pal-<g_target> unless a custom pal-* package is already declared
    xor r12d, r12d
    xor r13d, r13d                    # found_pal_target = 0
761: cmp r12, [rip + pkg_count]
    jae 762f
    imul rax, r12, PKG_NAME_MAX
    lea rdi, [rip + pkg_names]
    add rdi, rax
    lit rsi, "pal-"
    mov edx, 4
    call strncmp@PLT
    test eax, eax
    jnz 7611f
    mov r13d, 1
    jmp 762f
7611: inc r12
    jmp 761b
762: test r13d, r13d
    jnz 8f
    lea rdi, [rsp + 512]
    mov esi, 64
    lit rdx, "pal-%s"
    lea rcx, [rip + g_target]
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    call add_pkg_recursive
8:  cmp qword ptr [rip + g_include_tests], 0
    je 9f
    lit rdi, "testing"
    call add_pkg_recursive
9:  aret

# ------------------------------------------------------- recursive .s scan --
# collect_s_dir(rdi = dir_path)

# ======================================================== package commands ==
afn cmd_package_list, 1184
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
    imul rbx, r12, PKG_NAME_MAX
    lea rax, [rip + pkg_names]
    add rbx, rax
    imul r13, r12, PATH_MAX
    lea rax, [rip + pkg_dirs]
    add r13, rax
    # defaults: ver="0.1.0", libs="-", desc=""
    lea rdi, [rsp + 1024]
    lit rsi, "0.1.0"
    call safe_strcpy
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
    call safe_strcpy
    jmp 2b
21: sub rsp, 16
    mov [rsp], rdx
    mov [rsp + 8], rcx
    mov rdi, rcx
    lit rsi, "libs"
    call strcmp@PLT
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    add rsp, 16
    test eax, eax
    jnz 22f
    cmp byte ptr [rdx], 0
    je 2b
    lea rdi, [rsp + 768]
    mov rsi, rdx
    call safe_strcpy
    jmp 2b
22: sub rsp, 16
    mov [rsp], rdx
    mov rdi, rcx
    lit rsi, "version"
    call strcmp@PLT
    mov rdx, [rsp]
    add rsp, 16
    test eax, eax
    jnz 2b
    cmp byte ptr [rdx], 0
    je 2b
    lea rdi, [rsp + 1024]
    mov rsi, rdx
    call safe_strcpy
    jmp 2b
3:  mov rdi, r14
    call fclose@PLT
4:  lea r8, [rsp + 768]
    cmp byte ptr [r8], 0
    jne 5f
    lit r8, "-"
5:  lit rdi, "  %-14s %-9s %-17s %s\n"
    mov rsi, rbx
    lea rdx, [rsp + 1024]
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

# `anvil package:sync` - clone/pull framework_git into .asmvel/framework via git
afn cmd_package_sync, 128
    # Read framework_git from asmvel.packages (don't fail if packages not present yet)
    lea rdi, [rip + fw_git_url]
    lea rsi, [rip + def_fw_git]
    call safe_strcpy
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
    call safe_strcpy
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
    imul rax, r14, PKG_NAME_MAX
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

# `anvil package:install <github.com/owner/repo[@ref] | git-url> [name]`
afn cmd_package_install, 1152
    cmp qword ptr [rip + g_argc], 3
    jge 1f
    lit rdi, "Usage: anvil package:install <github.com/owner/repo[@ref] | git-url> [name]"
    call err_msg
    mov eax, 1
    aret
1:  mov rax, [rip + g_argv]
    mov rbx, [rax + 16]               # spec or git url
    # Direct host/owner/repo[@ref] mode (no explicit name): clone into .asmvel/pkg/<path> & record spec verbatim!
    cmp qword ptr [rip + g_argc], 4
    jge 15f
    mov rdi, rbx
    call is_remote_spec
    test eax, eax
    jz 15f
    mov rdi, rbx
    mov rsi, rsp                      # out_dir[PATH_MAX]
    call clone_direct_pkg
    test eax, eax
    jnz 8f
    mov rdi, rbx
    mov esi, 1
    call manifest_toggle
    lit rdi, "Installed direct Git package into .asmvel/pkg/ and added to asmvel.packages."
    call info_msg
    xor eax, eax
    aret
15: cmp qword ptr [rip + g_argc], 4
    jl 2f
    mov rax, [rip + g_argv]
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
    call safe_strcpy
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

# `anvil package:new <name>`
afn cmd_package_new, 640
    cmp qword ptr [rip + g_argc], 3
    jge 1f
    lit rdi, "Usage: anvil package:new <name>"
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
    lit rsi, "# packages/%s/%s.s\n.include \"asmvel.inc\"\n\n### Initialize the %s package.\n.globl %s_init\naction_fn %s_init\n    xor eax, eax\nend_fn\n"
    mov rdx, rbx
    mov rcx, rbx
    mov r8, rbx
    mov r9, rbx
    sub rsp, 16
    mov [rsp], rbx
    xor eax, eax
    call fprintf@PLT
    add rsp, 16
    mov rdi, r12
    call fclose@PLT
    # Generate packages/<name>/README.md automatically for self-documentation
    lea rdi, [rsp + 256]
    mov esi, 256
    lit rdx, "packages/%s/README.md"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 256]
    lit rsi, "w"
    call fopen@PLT
    test rax, rax
    jz 79f
    mov r12, rax
    mov rdi, r12
    lit rsi, "# `%s`\n\nCustom Asmvel package.\n\n## Install\n\n```bash\nanvil package:add %s\n```\n\n## Documentation\n\nAdd `###` doc-comments above `.globl` symbols and `.macro` definitions, then run `anvil doc`.\n"
    mov rdx, rbx
    mov rcx, rbx
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    call fclose@PLT
79: lit rdi, "Created new package with README.md under packages/."
    call info_msg
    xor eax, eax
    aret
8:  mov eax, 1
    aret

# `anvil package:search [query]` - Cargo-style search with hosted docs.rs links
afn cmd_package_search, 1600
    # [0..511] pkg_dir, [512..1023] conf_path, [1024..1535] line/desc, [1536]=namelist
    xor r15d, r15d                    # query (NULL = all)
    cmp qword ptr [rip + g_argc], 3
    jl 1f
    mov rax, [rip + g_argv]
    mov r15, [rax + 16]
1:  lit rdi, "packages"
    call is_dir
    test eax, eax
    jnz 2f
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "%s/packages"
    lea rcx, [rip + self_dir]
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call is_dir
    test eax, eax
    jnz 3f
    lit rdi, ".asmvel/framework/packages"
    call is_dir
    test eax, eax
    jz 8f
    mov rdi, rsp
    lit rsi, ".asmvel/framework/packages"
    call safe_strcpy
    jmp 3f
2:  mov rdi, rsp
    lit rsi, "packages"
    call safe_strcpy
3:  lit rdi, "\n  Asmvel Registry (https://jordan-hall.github.io/asmvel/packages/)\n  ------------------------------------------------------------------------------\n"
    xor eax, eax
    call printf@PLT
    mov rdi, rsp
    lea rsi, [rsp + 1536]
    xor edx, edx
    mov rcx, [rip + alphasort@GOTPCREL]
    call scandir@PLT
    test eax, eax
    jle 9f
    mov r12d, eax
    xor r13d, r13d
4:  cmp r13d, r12d
    jge 7f
    mov rax, [rsp + 1536]
    mov rax, [rax + r13*8]
    lea r14, [rax + 19]
    cmp byte ptr [r14], '.'
    je 6f
    test r15, r15
    jz 5f
    mov rdi, r14
    mov rsi, r15
    call strstr@PLT
    test rax, rax
    jz 6f
5:  lit rdi, "  asmvel/%-12s v0.4.0   https://jordan-hall.github.io/asmvel/packages/#pkg=%s\n"
    mov rsi, r14
    mov rdx, r14
    xor eax, eax
    call printf@PLT
6:  mov rax, [rsp + 1536]
    mov rdi, [rax + r13*8]
    call free@PLT
    inc r13d
    jmp 4b
7:  mov rdi, [rsp + 1536]
    call free@PLT
9:  lit rdi, "\n  Install: anvil package:add <name>  |  Direct GitHub: anvil package:install github.com/owner/repo@v0.4.0\n  Lockfile: anvil package:lock\n\n"
    xor eax, eax
    call printf@PLT
    xor eax, eax
    aret
8:  lit rdi, "No local packages directory found. Run `anvil package:sync` first."
    call err_msg
    mov eax, 1
    aret

# `anvil package:publish` - Validate Cargo-style package metadata & README before publishing
afn cmd_package_publish
    lit rdi, "package.conf"
    call file_exists
    test eax, eax
    jnz 1f
    lit rdi, "package.conf not found in current directory. Run inside a package root."
    call err_msg
    mov eax, 1
    aret
1:  lit rdi, "README.md"
    call file_exists
    test eax, eax
    jnz 2f
    lit rdi, "README.md missing. Add a package README.md for hosted docs.rs rendering."
    call err_msg
    mov eax, 1
    aret
2:  lit rdi, "\n   \033[42;30m READY \033[0m Package validated (package.conf + README.md present).\n\n  1) Tag & push your repo on GitHub (installable immediately by anyone):\n       git tag v0.4.0 && git push origin --tags\n       anvil package:install github.com/<owner>/<repo>@v0.4.0\n\n  2) To index in the hosted Asmvel Registry & docs.rs explorer:\n       Open a PR adding your repository to https://github.com/Jordan-Hall/asmvel\n\n"
    xor eax, eax
    call printf@PLT
    xor eax, eax
    aret

# `anvil package:lock` - Generate deterministic Cargo-style anvil.lock
afn cmd_package_lock, 1024
    # [0..511]=pkg_dir, [512..639]=git_sha, [640..895]=cmd
    call resolve_manifest
1:  lit rdi, "anvil.lock"
    lit rsi, "w"
    call fopen@PLT
    test rax, rax
    jnz 2f
    lit rdi, "Cannot write anvil.lock"
    call err_msg
    mov eax, 1
    aret
2:  mov r12, rax                      # FILE*
    # Query current git HEAD commit if inside a git repo
    mov byte ptr [rsp + 512], 0
    lit rdi, "git rev-parse --short=12 HEAD 2>/dev/null"
    lit rsi, "r"
    call popen@PLT
    test rax, rax
    jz 21f
    mov r13, rax
    lea rdi, [rsp + 512]
    mov esi, 64
    mov rdx, r13
    call fgets@PLT
    mov rdi, r13
    call pclose@PLT
    lea rdi, [rsp + 512]
    call trim_inplace
21: cmp byte ptr [rsp + 512], 0
    jne 22f
    lea rdi, [rsp + 512]
    lit rsi, "local"
    call safe_strcpy
22: mov rdi, r12
    lit rsi, "# This file is automatically generated by `anvil package:lock`.\n# Do not edit manually. Pin reproducible package graph for Asmvel.\nversion = 1\ngit_head = \"%s\"\n\n"
    lea rdx, [rsp + 512]
    xor eax, eax
    call fprintf@PLT

    xor r13d, r13d
3:  cmp r13, [rip + pkg_count]
    jae 7f
    imul rax, r13, PKG_NAME_MAX
    lea r14, [rip + pkg_names]
    add r14, rax
    mov rdi, r14
    mov rsi, rsp
    call find_pkg_dir
    mov rdi, r12
    lit rsi, "[[package]]\nname = \"%s\"\nversion = \"0.4.0\"\nsource = \"%s\"\n\n"
    mov rdx, r14
    mov rcx, rsp
    xor eax, eax
    call fprintf@PLT
    inc r13
    jmp 3b

7:  mov rdi, r12
    call fclose@PLT
    lit rdi, "Wrote anvil.lock with resolved package graph."
    call info_msg
    xor eax, eax
    aret

