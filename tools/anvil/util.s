.include "common.inc"

.bss
.balign 16
.globl g_argc
g_argc:       .skip 8
.globl g_argv
g_argv:       .skip 8
.globl self_dir
self_dir:     .skip PATH_MAX          # directory containing the anvil binary
.globl fw_git_url
fw_git_url:   .skip PATH_MAX          # framework_git = ... from asmvel.packages
.globl core_inc_dir
core_inc_dir: .skip PATH_MAX          # resolved path to packages/core (for as -I)
.globl pkg_names
pkg_names:    .skip MAX_PKGS * PKG_NAME_MAX  # resolved package names or github.com/owner/repo[@ref]
.globl pkg_dirs
pkg_dirs:     .skip MAX_PKGS * PATH_MAX
.globl pkg_count
pkg_count:    .skip 8
.globl lib_names
lib_names:    .skip MAX_LIBS * 64     # resolved shared library names (sqlite3, z, ssl, crypto)
.globl lib_paths
lib_paths:    .skip MAX_LIBS * PATH_MAX
.globl lib_count
lib_count:    .skip 8
.globl src_paths
src_paths:    .skip MAX_SRCS * PATH_MAX
.globl obj_paths
obj_paths:    .skip MAX_SRCS * PATH_MAX
.globl src_count
src_count:    .skip 8
.globl exec_argv
exec_argv:    .skip (MAX_SRCS + MAX_LIBS + 32) * 8
.globl line_buf
line_buf:     .skip 2048
.globl tmp_path
tmp_path:     .skip PATH_MAX
.globl tmp_path2
tmp_path2:    .skip PATH_MAX
.globl stat_a
stat_a:       .skip 144
.globl stat_b
stat_b:       .skip 144
.globl inc_mtime
inc_mtime:    .skip 8
.globl rebuilt_any
rebuilt_any:  .skip 8
.globl g_include_tests
g_include_tests: .skip 8
.globl g_cli_debug
g_cli_debug:   .skip 8
.globl g_cli_target
g_cli_target:  .skip 64
.globl g_cli_profile
g_cli_profile: .skip 32
.globl g_target
g_target:      .skip 64
.globl g_profile
g_profile:     .skip 32
# scaffold scratch
.globl sc_dir
sc_dir:       .skip 256
.globl sc_base
sc_base:      .skip 128
.globl sc_sym
sc_sym:       .skip 256
.globl sc_uri
sc_uri:       .skip 256
.globl sc_dot
sc_dot:       .skip 256
.globl sc_snake
sc_snake:     .skip 128

.section .rodata
.globl def_fw_git
def_fw_git:   .asciz "https://github.com/Jordan-Hall/asmvel.git"
.globl def_pkgs
def_pkgs:     .asciz "pal core crypto tls http database surreal redis view auth validation cache queue events mail lang rpc storage inertia ai gpu console"
.globl lib_search_1
lib_search_1: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so"
.globl lib_search_2
lib_search_2: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so.0"
.globl lib_search_3
lib_search_3: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so.1"
.globl lib_search_4
lib_search_4: .asciz "/usr/lib/x86_64-linux-gnu/lib%s.so.3"
.globl lib_search_5
lib_search_5: .asciz "/usr/lib64/lib%s.so"
.globl lib_search_6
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

# Bounded string copy into a PATH_MAX buffer (replaces unbounded strcpy@PLT)
# rdi = dst, rsi = src -> rax = dst
afn safe_strcpy
    mov rbx, rdi
    mov rcx, rsi
    mov rdi, rbx
    mov esi, PATH_MAX
    lit rdx, "%s"
    xor eax, eax
    call snprintf@PLT
    mov rax, rbx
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
    call safe_strcpy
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

# Locate directory of this anvil binary via /proc/self/exe -> self_dir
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
    call safe_strcpy
    aret

# ------------------------------------------------------- package resolver --
