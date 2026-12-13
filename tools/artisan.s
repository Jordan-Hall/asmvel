# ============================================================================
#  tools/artisan.s - Compiled native x86-64 assembly CLI & package manager
#
#  Builds into `./artisan` (ELF x86-64 binary, zero Go, zero Python required
#  for build / package:sync / package:install / make:* / serve / serve:tls).
#
#  Package resolution order for a project in cwd:
#    1. ./packages/<name>                 (local / third-party installed packages)
#    2. ./.asmvel/framework/packages/<name> (fetched via `artisan package:sync` git)
#    3. <artisan_bin_dir>/packages/<name>  (monorepo sibling packages/)
# ============================================================================
.intel_syntax noprefix

.equ MAX_PKGS,   64
.equ MAX_LIBS,   32
.equ MAX_SRCS,   512
.equ PATH_MAX,   512

# Clean 16-byte-aligned function frame macros
.set _art_frame, 8
.macro afn name, locals=0
    .text
    .globl \name
    \name:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    .set _art_frame, (((\locals) + 15) & -16) + 8
    sub rsp, _art_frame
.endm
.macro aret
    add rsp, _art_frame
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.endm
.macro lit reg, text
    .pushsection .rodata
    .Ll\@: .asciz "\text"
    .popsection
    lea \reg, [rip + .Ll\@]
.endm

.bss
.balign 16
g_argc:       .skip 8
g_argv:       .skip 8
self_dir:     .skip PATH_MAX          # directory containing the artisan binary
fw_git_url:   .skip PATH_MAX          # framework_git = ... from asmvel.packages
core_inc_dir: .skip PATH_MAX          # resolved path to packages/core (for as -I)
pkg_names:    .skip MAX_PKGS * 64     # resolved package names (in dep order)
pkg_dirs:     .skip MAX_PKGS * PATH_MAX
pkg_count:    .skip 8
lib_names:    .skip MAX_LIBS * 64     # resolved shared library names (sqlite3, z, ssl, crypto)
lib_paths:    .skip MAX_LIBS * PATH_MAX
lib_count:    .skip 8
src_paths:    .skip MAX_SRCS * PATH_MAX
obj_paths:    .skip MAX_SRCS * PATH_MAX
src_count:    .skip 8
exec_argv:    .skip (MAX_SRCS + MAX_LIBS + 32) * 8
line_buf:     .skip 2048
tmp_path:     .skip PATH_MAX
tmp_path2:    .skip PATH_MAX
stat_a:       .skip 144
stat_b:       .skip 144
inc_mtime:    .skip 8
rebuilt_any:  .skip 8
# scaffold scratch
sc_dir:       .skip 256
sc_base:      .skip 128
sc_sym:       .skip 256
sc_uri:       .skip 256
sc_dot:       .skip 256
sc_snake:     .skip 128

.section .rodata
def_fw_git:   .asciz "https://github.com/Jordan-Hall/asmvel.git"
def_pkgs:     .asciz "core crypto tls http database redis view auth validation cache queue events mail lang console"
lib_search_1: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so"
lib_search_2: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so.0"
lib_search_3: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so.1"
lib_search_4: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so.3"
lib_search_5: .asciz "/usr/lib64/lib%s.so"
lib_search_6: .asciz "/usr/lib/lib%s.so"

.text

# ----------------------------------------------------------- small helpers --
# info_msg(rdi = msg)
afn info_msg
    mov rbx, rdi
    lit rdi, "\n   \033[42;30m INFO \033[0m %s\n\n"
    mov rsi, rbx
    xor eax, eax
    call printf@PLT
    aret

# err_msg(rdi = msg)
afn err_msg
    mov rbx, rdi
    mov rdi, [rip + stderr@GOTPCREL]
    mov rdi, [rdi]
    lit rsi, "\n   \033[41;37m ERROR \033[0m %s\n\n"
    mov rdx, rbx
    xor eax, eax
    call fprintf@PLT
    aret

# mkdir_p(rdi = dir path)
afn mkdir_p, 528
    mov r12, rdi
    mov rdi, rsp
    mov rsi, r12
    call strcpy@PLT
    mov rbx, rsp
    cmp byte ptr [rbx], '/'
    jne 1f
    inc rbx
1:  mov al, [rbx]
    test al, al
    jz 2f
    cmp al, '/'
    jne 11f
    mov byte ptr [rbx], 0
    mov rdi, rsp
    mov esi, 0755
    call mkdir@PLT
    mov byte ptr [rbx], '/'
11: inc rbx
    jmp 1b
2:  mov rdi, rsp
    mov esi, 0755
    call mkdir@PLT
    aret

# run_proc(rdi = argv null-terminated) -> eax = exit status (0 ok, nonzero err)
afn run_proc, 16
    mov rbx, rdi
    call fork@PLT
    test eax, eax
    js 8f
    jnz 1f
    mov rdi, [rbx]
    mov rsi, rbx
    call execvp@PLT
    mov edi, 127
    call _exit@PLT
1:  mov r12d, eax
2:  mov edi, r12d
    mov rsi, rsp
    xor edx, edx
    call waitpid@PLT
    cmp eax, -1
    je 8f
    mov eax, [rsp]
    test eax, 0x7f
    jnz 8f
    shr eax, 8
    and eax, 0xff
    aret
8:  mov eax, 1
    aret

# file_mtime(rdi = path) -> rax = mtime or -1 if missing
afn file_mtime, 160
    mov rsi, rsp
    call stat@PLT
    test eax, eax
    jnz 8f
    mov rax, [rsp + 88]               # st_mtime on Linux x86-64
    aret
8:  mov rax, -1
    aret

# file_exists(rdi = path) -> eax = 1 yes / 0 no
afn file_exists
    xor esi, esi                      # F_OK
    call access@PLT
    xor ecx, ecx
    test eax, eax
    sete cl
    mov eax, ecx
    aret

# is_dir(rdi = path) -> eax = 1 yes / 0 no
afn is_dir, 160
    mov rsi, rsp
    call stat@PLT
    test eax, eax
    jnz 8f
    mov eax, [rsp + 24]               # st_mode
    and eax, 0170000
    cmp eax, 0040000                  # S_IFDIR
    sete al
    movzx eax, al
    aret
8:  xor eax, eax
    aret

# trim_inplace(rdi = str) -> rax = trimmed start
afn trim_inplace
    mov rbx, rdi
1:  movzx eax, byte ptr [rbx]
    cmp al, ' '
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
2:  mov rdi, rbx
    call strlen@PLT
    mov rcx, rax
3:  test rcx, rcx
    jz 4f
    movzx eax, byte ptr [rbx + rcx - 1]
    cmp al, ' '
    je 31f
    cmp al, 9
    je 31f
    cmp al, 13
    je 31f
    cmp al, 10
    je 31f
    jmp 4f
31: mov byte ptr [rbx + rcx - 1], 0
    dec rcx
    jmp 3b
4:  mov rax, rbx
    aret

# Locate directory of this artisan binary via /proc/self/exe -> self_dir
afn init_self_dir
    lit rdi, "/proc/self/exe"
    lea rsi, [rip + self_dir]
    mov edx, PATH_MAX - 1
    call readlink@PLT
    test rax, rax
    jle 8f
    lea rcx, [rip + self_dir]
    mov byte ptr [rcx + rax], 0
    mov rdi, rcx
    mov esi, '/'
    call strrchr@PLT
    test rax, rax
    jz 8f
    mov byte ptr [rax], 0
    aret
8:  lea rdi, [rip + self_dir]
    lit rsi, "."
    call strcpy@PLT
    aret

# ------------------------------------------------------- package resolver --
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
    mov rdi, rsp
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
    lit rax, "-o"
    mov [rbx + 16], rax
    lit rax, "build/app"
    mov [rbx + 24], rax
    mov r12d, 4
    xor r13d, r13d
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

# ======================================================= make:* generators ==
# Parse nested path raw (rdi) into sc_dir ("Admin/Billing"), sc_base ("User"), sc_sym ("Admin_Billing_User"), sc_uri, sc_dot
afn parse_nested_name, 256
    mov rbx, rdi
    mov byte ptr [rip + sc_dir], 0
    mov byte ptr [rip + sc_base], 0
    mov byte ptr [rip + sc_sym], 0
    mov byte ptr [rip + sc_uri], 0
    mov byte ptr [rip + sc_dot], 0
    # Split dir / base at last '/'
    mov rdi, rbx
    mov esi, '/'
    call strrchr@PLT
    test rax, rax
    jz 1f
    mov r12, rax
    sub r12, rbx
    lea rdi, [rip + sc_dir]
    mov rsi, rbx
    mov rdx, r12
    call strncpy@PLT
    lea rcx, [rip + sc_dir]
    mov byte ptr [rcx + r12], 0
    lea rdi, [rip + sc_base]
    lea rsi, [rbx + r12 + 1]
    call strcpy@PLT
    jmp 2f
1:  lea rdi, [rip + sc_base]
    mov rsi, rbx
    call strcpy@PLT
2:  # Build sc_sym (replace '/' and '-' with '_') and sc_uri (lowercase) and sc_dot (replace '/' with '.')
    mov r12, rbx
    lea r13, [rip + sc_sym]
    lea r14, [rip + sc_uri]
    lea r15, [rip + sc_dot]
3:  movzx eax, byte ptr [r12]
    test al, al
    jz 4f
    mov dl, al
    cmp dl, '/'
    je 31f
    cmp dl, '-'
    je 31f
    mov [r13], dl
    jmp 32f
31: mov byte ptr [r13], '_'
32: mov dl, al
    cmp dl, 'A'
    jb 33f
    cmp dl, 'Z'
    ja 33f
    add dl, 32
33: mov [r14], dl
    cmp dl, '/'
    jne 34f
    mov dl, '.'
34: mov [r15], dl
    inc r12
    inc r13
    inc r14
    inc r15
    jmp 3b
4:  mov byte ptr [r13], 0
    mov byte ptr [r14], 0
    mov byte ptr [r15], 0
    aret

# Write new file rdi with contents rsi (fails if exists, creates parent dirs)
afn write_new_file, 528
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rbx
    call file_exists
    test eax, eax
    jz 1f
    lit rdi, "File already exists."
    call err_msg
    mov eax, 1
    aret
1:  mov rdi, rsp
    mov rsi, rbx
    call strcpy@PLT
    mov rdi, rsp
    mov esi, '/'
    call strrchr@PLT
    test rax, rax
    jz 2f
    mov byte ptr [rax], 0
    mov rdi, rsp
    call mkdir_p
2:  mov rdi, rbx
    lit rsi, "w"
    call fopen@PLT
    test rax, rax
    jz 8f
    mov r13, rax
    mov rdi, r12
    call strlen@PLT
    mov rdi, r12
    mov rdx, rax
    mov esi, 1
    mov rcx, r13
    call fwrite@PLT
    mov rdi, r13
    call fclose@PLT
    lit rdi, "Created file."
    call info_msg
    xor eax, eax
    aret
8:  lit rdi, "Cannot write file."
    call err_msg
    mov eax, 1
    aret

# Generic scaffold commands (controller, middleware, model, migration, view, job, event, listener, mail, command, seeder)
afn cmd_make, 2048
    # rdi = kind ("controller", "middleware", "model", "migration", "view", "job", "event", "listener", "mail", "command", "seeder")
    mov rbx, rdi
    cmp qword ptr [rip + g_argc], 3
    jge 1f
    lit rdi, "Missing name argument."
    call err_msg
    mov eax, 1
    aret
1:  mov rax, [rip + g_argv]
    mov r12, [rax + 16]               # raw name
    mov rdi, r12
    call parse_nested_name
    # dispatch by kind
    mov rdi, rbx
    lit rsi, "controller"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_mw
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Http/Controllers/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Http/Controllers/%s.s\n.include \"asmvel.inc\"\n\n# Route: route GET, \"/%s\", %s_index, \"%s.index\"\ncontroller_fn %s_index\n    view_var \"title\", \"%s\"\n    view \"%s.index\"\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_uri]
    lea r9, [rip + sc_sym]
    sub rsp, 32
    lea rax, [rip + sc_dot]
    mov [rsp], rax
    lea rax, [rip + sc_sym]
    mov [rsp + 8], rax
    lea rax, [rip + sc_base]
    mov [rsp + 16], rax
    lea rax, [rip + sc_dot]
    mov [rsp + 24], rax
    xor eax, eax
    call snprintf@PLT
    add rsp, 32
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_mw:
    mov rdi, rbx
    lit rsi, "middleware"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_model
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Http/Middleware/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Http/Middleware/%s.s\n.include \"asmvel.inc\"\n\nmiddleware_fn %s\n    call_next\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_sym]
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_model:
    mov rdi, rbx
    lit rsi, "model"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_mig
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Models/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Models/%s.s\n.include \"asmvel.inc\"\n\nmodel %s, \"%ss\", fillable=\"\"\nmodel_controller %sController, %s\n"
    mov rcx, r12
    lea r8, [rip + sc_sym]
    lea r9, [rip + sc_uri]
    sub rsp, 16
    lea rax, [rip + sc_sym]
    mov [rsp], rax
    mov [rsp + 8], rax
    xor eax, eax
    call snprintf@PLT
    add rsp, 16
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_mig:
    mov rdi, rbx
    lit rsi, "migration"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_view
    # timestamp
    sub rsp, 80
    xor edi, edi
    call time@PLT
    mov [rsp], rax
    mov rdi, rsp
    call localtime@PLT
    lea rdi, [rsp + 16]
    mov esi, 48
    lit rdx, "%Y_%m_%d_%H%M%S"
    mov rcx, rax
    call strftime@PLT
    lea rdi, [rsp + 80]
    mov esi, 512
    cmp byte ptr [rip + sc_dir], 0
    je 21f
    lit rdx, "database/migrations/%s/%s_%s.sql"
    lea rcx, [rip + sc_dir]
    lea r8, [rsp + 16]
    lea r9, [rip + sc_base]
    xor eax, eax
    call snprintf@PLT
    jmp 22f
21: lit rdx, "database/migrations/%s_%s.sql"
    lea rcx, [rsp + 16]
    lea r8, [rip + sc_base]
    xor eax, eax
    call snprintf@PLT
22: add rsp, 80
    lea rdi, [rsp]
    lit rsi, "-- up\n\n-- @down\n"
    call write_new_file
    aret
.Lmk_view:
    mov rdi, rbx
    lit rsi, "view"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_job
    # Convert dots to slashes in sc_uri
    lea rdi, [rsp + 512]
    mov rsi, r12
    call strcpy@PLT
    lea rcx, [rsp + 512]
31: mov al, [rcx]
    test al, al
    jz 32f
    cmp al, '.'
    jne 311f
    mov byte ptr [rcx], '/'
311: inc rcx
    jmp 31b
32: lea rdi, [rsp]
    mov esi, 512
    lit rdx, "resources/views/%s.html"
    lea rcx, [rsp + 512]
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lit rsi, "@extends('layouts.app')\n@section('title', 'Page')\n@section('content')\n<h1>{{ $title }}</h1>\n@endsection\n"
    call write_new_file
    aret
.Lmk_job:
    mov rdi, rbx
    lit rsi, "job"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_event
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Jobs/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Jobs/%s.s\n.include \"asmvel.inc\"\n\njob \"%s\", %s\n\naction_fn %s\n    log_info \"%s handled\"\n    xor eax, eax\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_sym]
    lea r9, [rip + sc_sym]
    sub rsp, 16
    lea rax, [rip + sc_sym]
    mov [rsp], rax
    mov [rsp + 8], rax
    xor eax, eax
    call snprintf@PLT
    add rsp, 16
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_event:
    mov rdi, rbx
    lit rsi, "event"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_listener
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Events/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Events/%s.s\n.include \"asmvel.inc\"\n\naction_fn %s_dispatch\n    event \"%s\", rdi, rsi\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_sym]
    lea r9, [rip + sc_sym]
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_listener:
    mov rdi, rbx
    lit rsi, "listener"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_mail
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Listeners/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Listeners/%s.s\n.include \"asmvel.inc\"\n\naction_fn %s\n    log_info \"%s handled\"\n    xor eax, eax\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_sym]
    lea r9, [rip + sc_sym]
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_mail:
    mov rdi, rbx
    lit rsi, "mail"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_cmd
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Mail/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Mail/%s.s\n.include \"asmvel.inc\"\n\naction_fn %s_send\n    cstr rdx, \"%s\"\n    cstr rcx, \"emails.%s\"\n    call av_mail_view\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_sym]
    lea r9, [rip + sc_base]
    sub rsp, 16
    lea rax, [rip + sc_dot]
    mov [rsp], rax
    xor eax, eax
    call snprintf@PLT
    add rsp, 16
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_cmd:
    mov rdi, rbx
    lit rsi, "command"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_seeder
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "app/Console/Commands/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# app/Console/Commands/%s.s\n.include \"asmvel.inc\"\n\ncommand \"app:%s\", cmd_%s, \"Command description\"\n\naction_fn cmd_%s\n    cstr rdi, \"%s ran.\\n\"\n    call av_print_cstr\n    xor eax, eax\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_uri]
    lea r9, [rip + sc_sym]
    sub rsp, 16
    lea rax, [rip + sc_sym]
    mov [rsp], rax
    mov [rsp + 8], rax
    xor eax, eax
    call snprintf@PLT
    add rsp, 16
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_seeder:
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "database/seeders/%s.sql"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lit rsi, "-- Seeder SQL\n"
    call write_new_file
    aret

# ============================================================== usage / main
afn print_usage
    lit rdi, "\nAsmvel artisan (compiled native x86-64 CLI)\n\n  build                         Assemble enabled packages & app into build/app\n  serve                         Build, then serve HTTP/1.1 (prefork + epoll)\n  serve:tls                     Build, then serve HTTPS natively (OpenSSL 3, zero Go)\n  view:cache                    Compile all Blade templates AOT to x86-64 machine code\n  view:clear                    Remove AOT compiled views\n  test                          Run the end-to-end test suite\n\n  Packages (git-backed):\n  package:list                  List active packages, deps, and libraries\n  package:sync                  Fetch/update framework packages via git (asmvel.packages)\n  package:install <url> [name]  Install a package from a git repository\n  package:add <name>            Enable a package in asmvel.packages\n  package:remove <name>         Disable a package in asmvel.packages\n  package:new <name>            Scaffold a new package under packages/<name>\n\n  Generators (support nested paths like Admin/UserController):\n  make:controller Name          make:middleware Name      make:model Name\n  make:migration name           make:view dotted.name     make:job Name\n  make:event Name               make:listener Name        make:mail Name\n  make:command Name             make:seeder Name\n\n  Any other command builds and runs build/app <command>:\n"
    xor eax, eax
    call printf@PLT
    lit rdi, "build/app"
    call file_exists
    test eax, eax
    jz 9f
    sub rsp, 32
    lit rax, "build/app"
    mov [rsp], rax
    lit rax, "list"
    mov [rsp + 8], rax
    mov qword ptr [rsp + 16], 0
    mov rdi, rsp
    call run_proc
    add rsp, 32
9:  aret

afn main, 64
    mov [rip + g_argc], rdi
    mov [rip + g_argv], rsi
    call init_self_dir
    cmp qword ptr [rip + g_argc], 2
    jge 1f
    call print_usage
    xor eax, eax
    aret
1:  mov rax, [rip + g_argv]
    mov rbx, [rax + 8]                # cmd
    # list / -h / --help
    mov rdi, rbx
    lit rsi, "list"
    call strcmp@PLT
    test eax, eax
    jz .Lm_help
    mov rdi, rbx
    lit rsi, "-h"
    call strcmp@PLT
    test eax, eax
    jz .Lm_help
    mov rdi, rbx
    lit rsi, "--help"
    call strcmp@PLT
    test eax, eax
    jnz 2f
.Lm_help:
    call print_usage
    xor eax, eax
    aret
2:  # build
    mov rdi, rbx
    lit rsi, "build"
    call strcmp@PLT
    test eax, eax
    jnz 3f
    call cmd_build
    test eax, eax
    jnz 21f
    lit rdi, "Built build/app."
    call info_msg
    xor eax, eax
21: aret
3:  # package:*
    mov rdi, rbx
    lit rsi, "package:list"
    call strcmp@PLT
    test eax, eax
    jnz 31f
    call cmd_package_list
    aret
31: mov rdi, rbx
    lit rsi, "package:sync"
    call strcmp@PLT
    test eax, eax
    jnz 32f
    call cmd_package_sync
    aret
32: mov rdi, rbx
    lit rsi, "package:install"
    call strcmp@PLT
    test eax, eax
    jnz 33f
    call cmd_package_install
    aret
33: mov rdi, rbx
    lit rsi, "package:add"
    call strcmp@PLT
    test eax, eax
    jnz 34f
    cmp qword ptr [rip + g_argc], 3
    jl 331f
    mov rax, [rip + g_argv]
    mov rdi, [rax + 16]
    mov esi, 1
    call manifest_toggle
    lit rdi, "Enabled package in asmvel.packages."
    call info_msg
    xor eax, eax
    aret
331: lit rdi, "Usage: artisan package:add <name>"
    call err_msg
    mov eax, 1
    aret
34: mov rdi, rbx
    lit rsi, "package:remove"
    call strcmp@PLT
    test eax, eax
    jnz 35f
    cmp qword ptr [rip + g_argc], 3
    jl 341f
    mov rax, [rip + g_argv]
    mov rdi, [rax + 16]
    xor esi, esi
    call manifest_toggle
    lit rdi, "Removed package from asmvel.packages."
    call info_msg
    xor eax, eax
    aret
341: lit rdi, "Usage: artisan package:remove <name>"
    call err_msg
    mov eax, 1
    aret
35: mov rdi, rbx
    lit rsi, "package:new"
    call strcmp@PLT
    test eax, eax
    jnz 4f
    call cmd_package_new
    aret
4:  # view:cache / view:clear
    mov rdi, rbx
    lit rsi, "view:cache"
    call strcmp@PLT
    test eax, eax
    jnz 41f
    call cmd_view_cache
    aret
41: mov rdi, rbx
    lit rsi, "view:clear"
    call strcmp@PLT
    test eax, eax
    jnz 5f
    call cmd_view_clear
    aret
5:  # test
    mov rdi, rbx
    lit rsi, "test"
    call strcmp@PLT
    test eax, eax
    jnz 6f
    call cmd_build
    test eax, eax
    jnz 51f
    lit rax, "python3"
    mov [rsp], rax
    lit rax, "tests/e2e.py"
    mov [rsp + 8], rax
    mov qword ptr [rsp + 16], 0
    mov rdi, rsp
    call run_proc
51: aret
6:  # make:*
    mov rdi, rbx
    lit rsi, "make:"
    mov edx, 5
    call strncmp@PLT
    test eax, eax
    jnz 7f
    lea rdi, [rbx + 5]
    call cmd_make
    aret
7:  # Everything else (serve, serve:tls, migrate, route:list, about, ...): build & execvp build/app
    call cmd_build
    test eax, eax
    jnz 79f
    lea r12, [rip + exec_argv]
    lit rax, "build/app"
    mov [r12], rax
    mov r13, 1
    mov r14, [rip + g_argv]
71: cmp r13, [rip + g_argc]
    jae 72f
    mov rax, [r14 + r13*8]
    mov [r12 + r13*8], rax
    inc r13
    jmp 71b
72: mov qword ptr [r12 + r13*8], 0
    lit rdi, "build/app"
    mov rsi, r12
    call execvp@PLT
    lit rdi, "Failed to exec build/app."
    call err_msg
    mov eax, 1
79: aret
