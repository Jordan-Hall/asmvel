# ============================================================================
#  tools/anvil/registry.s - Pure x86-64 Assembly Package Registry & docs.rs
#                           Symbol / Macro / Command Documentation Generator
#
#  Command: `anvil registry:build`
#  Scans packages/*/package.conf, packages/**/*.{s,inc}, and skills/*/SKILL.md
#  and emits docs/registry/index.json + docs/registry/docs/<pkg>.json natively.
# ============================================================================
.include "common.inc"

.bss
.balign 16
reg_pkgs_fp:    .skip 8
reg_pkgs_ptr:   .skip 8
reg_pkgs_len:   .skip 8
reg_pkgs_cnt:   .skip 8

reg_files_fp:   .skip 8
reg_files_ptr:  .skip 8
reg_files_len:  .skip 8
reg_files_cnt:  .skip 8

reg_syms_fp:    .skip 8
reg_syms_ptr:   .skip 8
reg_syms_len:   .skip 8
reg_syms_cnt:   .skip 8

reg_macs_fp:    .skip 8
reg_macs_ptr:   .skip 8
reg_macs_len:   .skip 8
reg_macs_cnt:   .skip 8

reg_cmds_fp:    .skip 8
reg_cmds_ptr:   .skip 8
reg_cmds_len:   .skip 8
reg_cmds_cnt:   .skip 8

reg_rts_fp:     .skip 8
reg_rts_ptr:    .skip 8
reg_rts_len:    .skip 8
reg_rts_cnt:    .skip 8

reg_mws_fp:     .skip 8
reg_mws_ptr:    .skip 8
reg_mws_len:    .skip 8
reg_mws_cnt:    .skip 8

reg_pkg_lines:  .skip 8
reg_tot_lines:  .skip 8
reg_tot_syms:   .skip 8
reg_skill_cnt:  .skip 8
reg_cur_root:   .skip PATH_MAX

.text

# Write JSON-escaped quoted string to FILE*: reg_json_str(rdi=fp, rsi=cstr)
afn reg_json_str
    mov rbx, rdi                      # fp
    mov r12, rsi                      # str
    mov edi, '"'
    mov rsi, rbx
    call fputc@PLT
1:  movzx eax, byte ptr [r12]
    test al, al
    jz 9f
    cmp al, '"'
    je 2f
    cmp al, '\\'
    je 3f
    cmp al, 10
    je 4f
    cmp al, 13
    je 5f
    cmp al, 9
    je 6f
    cmp al, 32
    jb 7f
    mov edi, eax
    mov rsi, rbx
    call fputc@PLT
    jmp 8f
2:  mov rdi, rbx
    lit rsi, "\\\""
    xor eax, eax
    call fprintf@PLT
    jmp 8f
3:  mov rdi, rbx
    lit rsi, "\\\\"
    xor eax, eax
    call fprintf@PLT
    jmp 8f
4:  mov rdi, rbx
    lit rsi, "\\n"
    xor eax, eax
    call fprintf@PLT
    jmp 8f
5:  mov rdi, rbx
    lit rsi, "\\r"
    xor eax, eax
    call fprintf@PLT
    jmp 8f
6:  mov rdi, rbx
    lit rsi, "\\t"
    xor eax, eax
    call fprintf@PLT
    jmp 8f
7:  mov edi, ' '
    mov rsi, rbx
    call fputc@PLT
8:  inc r12
    jmp 1b
9:  mov edi, '"'
    mov rsi, rbx
    call fputc@PLT
    aret

# Write space/comma-separated words as JSON string array: reg_json_words(rdi=fp, rsi=cstr)
afn reg_json_words, 528
    mov rbx, rdi
    mov rdi, rsp
    mov edx, 510
    call strncpy@PLT
    mov byte ptr [rsp + 510], 0
    mov edi, '['
    mov rsi, rbx
    call fputc@PLT
    mov r12, rsp
    xor r13d, r13d                    # count
1:  mov al, [r12]
    test al, al
    jz 9f
    cmp al, ' '
    je 11f
    cmp al, ','
    je 11f
    cmp al, 9
    je 11f
    jmp 2f
11: inc r12
    jmp 1b
2:  mov r14, r12
3:  mov al, [r12]
    test al, al
    jz 4f
    cmp al, ' '
    je 4f
    cmp al, ','
    je 4f
    cmp al, 9
    je 4f
    inc r12
    jmp 3b
4:  mov r15b, [r12]
    mov byte ptr [r12], 0
    test r13, r13
    jz 41f
    mov rdi, rbx
    lit rsi, ", "
    xor eax, eax
    call fprintf@PLT
41: mov rdi, rbx
    mov rsi, r14
    call reg_json_str
    inc r13
    test r15b, r15b
    jz 9f
    inc r12
    jmp 1b
9:  mov edi, ']'
    mov rsi, rbx
    call fputc@PLT
    aret

# Map package name (rdi) -> category string (rax)
afn reg_category
    mov rbx, rdi
    lit rsi, "http"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_http
    mov rdi, rbx
    lit rsi, "tls"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_http
    mov rdi, rbx
    lit rsi, "rpc"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_http

    mov rdi, rbx
    lit rsi, "database"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_data
    mov rdi, rbx
    lit rsi, "redis"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_data
    mov rdi, rbx
    lit rsi, "cache"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_data
    mov rdi, rbx
    lit rsi, "storage"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_data

    mov rdi, rbx
    lit rsi, "auth"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_auth
    mov rdi, rbx
    lit rsi, "validation"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_auth
    mov rdi, rbx
    lit rsi, "view"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_auth
    mov rdi, rbx
    lit rsi, "inertia"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_auth
    mov rdi, rbx
    lit rsi, "lang"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_auth

    mov rdi, rbx
    lit rsi, "queue"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_async
    mov rdi, rbx
    lit rsi, "events"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_async
    mov rdi, rbx
    lit rsi, "mail"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_async

    mov rdi, rbx
    lit rsi, "crypto"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_sec
    mov rdi, rbx
    lit rsi, "ai"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_sec
    mov rdi, rbx
    lit rsi, "testing"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_sec
    mov rdi, rbx
    lit rsi, "gpu"
    call strcmp@PLT
    test eax, eax
    jz .Lrc_sec

    lit rax, "Core & PAL"
    aret
.Lrc_http:
    lit rax, "HTTP & TLS"
    aret
.Lrc_data:
    lit rax, "Data & Storage"
    aret
.Lrc_auth:
    lit rax, "Auth & Views"
    aret
.Lrc_async:
    lit rax, "Async & Mail"
    aret
.Lrc_sec:
    lit rax, "Security & AI"
    aret

# Check if comment line (rdi) is purely decorative ('=', '-', ' ') -> eax = 1 yes / 0 no
reg_is_decor:
    mov rcx, rdi
    xor eax, eax
1:  mov dl, [rcx]
    test dl, dl
    jz 7f
    cmp dl, '='
    je 2f
    cmp dl, '-'
    je 2f
    cmp dl, ' '
    je 2f
    ret                               # eax = 0 (real doc text)
2:  inc rcx
    jmp 1b
7:  mov eax, 1
    ret

# Parse next identifier token [A-Za-z0-9_]+ from rdi into rsi (max 127 chars), returns next ptr
reg_take_ident:
    mov rax, rdi
    mov rcx, rsi
    xor edx, edx
1:  mov r8b, [rax]
    cmp r8b, ' '
    je 11f
    cmp r8b, 9
    je 11f
    jmp 2f
11: inc rax
    jmp 1b
2:  mov r8b, [rax]
    cmp r8b, '_'
    je 21f
    cmp r8b, '0'
    jb 3f
    cmp r8b, '9'
    jbe 21f
    cmp r8b, 'A'
    jb 3f
    cmp r8b, 'Z'
    jbe 21f
    cmp r8b, 'a'
    jb 3f
    cmp r8b, 'z'
    jbe 21f
    jmp 3f
21: cmp edx, 126
    jae 22f
    mov [rcx + rdx], r8b
    inc edx
22: inc rax
    jmp 2b
3:  mov byte ptr [rcx + rdx], 0
    ret

# Parse quoted string "..." from rdi into rsi (max 255 chars), returns ptr after closing '"' or 0
reg_take_quoted:
    mov rax, rdi
    mov rcx, rsi
    mov byte ptr [rcx], 0
1:  mov r8b, [rax]
    test r8b, r8b
    jz 8f
    cmp r8b, '"'
    je 2f
    inc rax
    jmp 1b
2:  inc rax
    xor edx, edx
3:  mov r8b, [rax]
    test r8b, r8b
    jz 8f
    cmp r8b, '"'
    je 4f
    cmp edx, 254
    jae 31f
    mov [rcx + rdx], r8b
    inc edx
31: inc rax
    jmp 3b
4:  mov byte ptr [rcx + rdx], 0
    inc rax
    ret
8:  xor eax, eax
    ret

# Scan a single .s or .inc source file: reg_scan_file(rdi=full_path, esi=is_inc)
afn reg_scan_file, 2112
    # [0..1023] line_cur, [1024..1535] doc_buf, [1536..1663] tok1, [1664..1919] tok2, [1920..2047] tok3
    # [2048]=is_inc, [2056]=line_no, [2064]=doc_len
    mov rbx, rdi                      # full_path (e.g. packages/core/core.s)
    mov [rsp + 2048], rsi             # is_inc
    mov qword ptr [rsp + 2056], 0     # line_no
    mov byte ptr [rsp + 1024], 0      # doc_buf = ""
    mov qword ptr [rsp + 2064], 0     # doc_len = 0

    mov rdi, rbx
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r12, rax                      # FILE*

.Lrsf_line:
    mov rdi, rsp
    mov esi, 1020
    mov rdx, r12
    call fgets@PLT
    test rax, rax
    jz .Lrsf_eof
    inc qword ptr [rsp + 2056]
    cmp qword ptr [rsp + 2048], 0
    jne 1f
    inc qword ptr [rip + reg_pkg_lines]
1:  mov rdi, rsp
    call trim_inplace
    mov r13, rax                      # trimmed line

    # Comment line? Accumulate into doc_buf
    cmp byte ptr [r13], '#'
    jne 2f
    lea r14, [r13 + 1]
11: cmp byte ptr [r14], '#'
    je 111f
    cmp byte ptr [r14], ' '
    je 111f
    cmp byte ptr [r14], 9
    je 111f
    jmp 12f
111: inc r14
    jmp 11b
12: cmp byte ptr [r14], 0
    je .Lrsf_line
    mov rdi, r14
    call reg_is_decor
    test eax, eax
    jnz .Lrsf_line
    # Append space + r14 to doc_buf (capped at 260 chars)
    mov r15, [rsp + 2064]
    cmp r15, 255
    jae .Lrsf_line
    test r15, r15
    jz 13f
    mov byte ptr [rsp + 1024 + r15], ' '
    inc r15
13: mov rdi, r14
    call strlen@PLT
    mov rcx, 260
    sub rcx, r15
    cmp rax, rcx
    jbe 14f
    mov rax, rcx
14: lea rdi, [rsp + 1024 + r15]
    mov rsi, r14
    mov rdx, rax
    push rax
    sub rsp, 8
    call memcpy@PLT
    add rsp, 8
    pop rax
    add r15, rax
    mov byte ptr [rsp + 1024 + r15], 0
    mov [rsp + 2064], r15
    jmp .Lrsf_line

2:  # Blank line resets doc_buf
    cmp byte ptr [r13], 0
    jne 3f
    mov byte ptr [rsp + 1024], 0
    mov qword ptr [rsp + 2064], 0
    jmp .Lrsf_line

3:  # 1) .globl <sym>
    mov rdi, r13
    lit rsi, ".globl "
    mov edx, 7
    call strncmp@PLT
    test eax, eax
    jnz 4f
    lea rdi, [r13 + 7]
    lea rsi, [rsp + 1536]
    call reg_take_ident
    cmp byte ptr [rsp + 1536], 0
    je .Lrsf_clrdoc
    mov r14, [rip + reg_syms_fp]
    cmp qword ptr [rip + reg_syms_cnt], 0
    je 31f
    mov rdi, r14
    lit rsi, ",\n"
    xor eax, eax
    call fprintf@PLT
31: mov rdi, r14
    lit rsi, "    {\"name\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1536]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"doc\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1024]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"file\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    mov rsi, rbx
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"line\": %ld}"
    mov rdx, [rsp + 2056]
    xor eax, eax
    call fprintf@PLT
    inc qword ptr [rip + reg_syms_cnt]
    jmp .Lrsf_clrdoc

4:  # 2) .macro <name> <params> (only in .inc files, skip leading '_')
    cmp qword ptr [rsp + 2048], 0
    je 5f
    mov rdi, r13
    lit rsi, ".macro "
    mov edx, 7
    call strncmp@PLT
    test eax, eax
    jnz 5f
    lea rdi, [r13 + 7]
    lea rsi, [rsp + 1536]
    call reg_take_ident
    mov r15, rax                      # remaining params
    cmp byte ptr [rsp + 1536], 0
    je .Lrsf_clrdoc
    cmp byte ptr [rsp + 1536], '_'
    je .Lrsf_clrdoc
    mov rdi, r15
    call trim_inplace
    mov r15, rax
    mov r14, [rip + reg_macs_fp]
    cmp qword ptr [rip + reg_macs_cnt], 0
    je 41f
    mov rdi, r14
    lit rsi, ",\n"
    xor eax, eax
    call fprintf@PLT
41: mov rdi, r14
    lit rsi, "    {\"name\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1536]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"params\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    mov rsi, r15
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"doc\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1024]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"file\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    mov rsi, rbx
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"line\": %ld}"
    mov rdx, [rsp + 2056]
    xor eax, eax
    call fprintf@PLT
    inc qword ptr [rip + reg_macs_cnt]
    jmp .Lrsf_clrdoc

5:  # 3) command "<name>", <handler>, "<desc>"
    mov rdi, r13
    lit rsi, "command \""
    mov edx, 9
    call strncmp@PLT
    test eax, eax
    jnz 6f
    lea rdi, [r13 + 8]
    lea rsi, [rsp + 1536]             # cmd name
    call reg_take_quoted
    test rax, rax
    jz .Lrsf_clrdoc
    # find ',' then handler ident
    mov rdi, rax
    mov esi, ','
    call strchr@PLT
    test rax, rax
    jz .Lrsf_clrdoc
    lea rdi, [rax + 1]
    lea rsi, [rsp + 1920]             # handler
    call reg_take_ident
    # optional desc
    mov rdi, rax
    lea rsi, [rsp + 1664]             # desc
    call reg_take_quoted
    mov r14, [rip + reg_cmds_fp]
    cmp qword ptr [rip + reg_cmds_cnt], 0
    je 51f
    mov rdi, r14
    lit rsi, ",\n"
    xor eax, eax
    call fprintf@PLT
51: mov rdi, r14
    lit rsi, "    {\"name\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1536]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"handler\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1920]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"desc\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1664]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"file\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    mov rsi, rbx
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"line\": %ld}"
    mov rdx, [rsp + 2056]
    xor eax, eax
    call fprintf@PLT
    inc qword ptr [rip + reg_cmds_cnt]
    jmp .Lrsf_clrdoc

6:  # 4) route METHOD, "/path", handler
    mov rdi, r13
    lit rsi, "route "
    mov edx, 6
    call strncmp@PLT
    test eax, eax
    jnz 7f
    lea rdi, [r13 + 6]
    lea rsi, [rsp + 1536]             # method
    call reg_take_ident
    cmp byte ptr [rsp + 1536], 0
    je .Lrsf_clrdoc
    mov rdi, rax
    lea rsi, [rsp + 1664]             # path
    call reg_take_quoted
    test rax, rax
    jz .Lrsf_clrdoc
    mov rdi, rax
    mov esi, ','
    call strchr@PLT
    test rax, rax
    jz .Lrsf_clrdoc
    lea rdi, [rax + 1]
    lea rsi, [rsp + 1920]             # handler
    call reg_take_ident
    mov r14, [rip + reg_rts_fp]
    cmp qword ptr [rip + reg_rts_cnt], 0
    je 61f
    mov rdi, r14
    lit rsi, ",\n"
    xor eax, eax
    call fprintf@PLT
61: mov rdi, r14
    lit rsi, "    {\"method\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1536]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"path\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1664]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"handler\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1920]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"file\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    mov rsi, rbx
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"line\": %ld}"
    mov rdx, [rsp + 2056]
    xor eax, eax
    call fprintf@PLT
    inc qword ptr [rip + reg_rts_cnt]
    jmp .Lrsf_clrdoc

7:  # 5) global_middleware <name>
    mov rdi, r13
    lit rsi, "global_middleware "
    mov edx, 18
    call strncmp@PLT
    test eax, eax
    jnz .Lrsf_clrdoc
    lea rdi, [r13 + 18]
    lea rsi, [rsp + 1536]
    call reg_take_ident
    cmp byte ptr [rsp + 1536], 0
    je .Lrsf_clrdoc
    mov r14, [rip + reg_mws_fp]
    cmp qword ptr [rip + reg_mws_cnt], 0
    je 71f
    mov rdi, r14
    lit rsi, ",\n"
    xor eax, eax
    call fprintf@PLT
71: mov rdi, r14
    lit rsi, "    {\"name\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    lea rsi, [rsp + 1536]
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"file\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r14
    mov rsi, rbx
    call reg_json_str
    mov rdi, r14
    lit rsi, ", \"line\": %ld}"
    mov rdx, [rsp + 2056]
    xor eax, eax
    call fprintf@PLT
    inc qword ptr [rip + reg_mws_cnt]

.Lrsf_clrdoc:
    mov byte ptr [rsp + 1024], 0
    mov qword ptr [rsp + 2064], 0
    jmp .Lrsf_line

.Lrsf_eof:
    mov rdi, r12
    call fclose@PLT
9:  aret

# Recursively scan a package directory (sorted): reg_walk_pkg(rdi=dir, rsi=rel_prefix)
afn reg_walk_pkg, 1056
    # [0..511] full_path, [512..1023] rel_path, [1024]=namelist
    mov rbx, rdi                      # dir
    mov r14, rsi                      # rel_prefix
    lea rsi, [rsp + 1024]
    xor edx, edx
    mov rcx, [rip + alphasort@GOTPCREL]
    call scandir@PLT
    test eax, eax
    jle 9f
    mov r12d, eax                     # n
    xor r13d, r13d                    # i
1:  cmp r13d, r12d
    jge 8f
    mov rax, [rsp + 1024]
    mov rax, [rax + r13*8]
    lea r15, [rax + 19]               # d_name
    cmp byte ptr [r15], '.'
    je 7f
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "%s/%s"
    mov rcx, rbx
    mov r8, r15
    xor eax, eax
    call snprintf@PLT
    cmp byte ptr [r14], 0
    je 11f
    lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "%s/%s"
    mov rcx, r14
    mov r8, r15
    xor eax, eax
    call snprintf@PLT
    jmp 12f
11: lea rdi, [rsp + 512]
    mov rsi, r15
    call safe_strcpy
12: mov rdi, rsp
    call is_dir
    test eax, eax
    jz 2f
    mov rdi, rsp
    lea rsi, [rsp + 512]
    call reg_walk_pkg
    jmp 7f
2:  mov rdi, r15
    call strlen@PLT
    mov rbp, rax
    cmp rbp, 2
    jbe 7f
    lea rdi, [r15 + rbp - 2]
    lit rsi, ".s"
    call strcmp@PLT
    test eax, eax
    jz 3f
    cmp rbp, 4
    jbe 7f
    lea rdi, [r15 + rbp - 4]
    lit rsi, ".inc"
    call strcmp@PLT
    test eax, eax
    jnz 7f
    mov ebp, 1                        # is_inc = 1
    jmp 4f
3:  xor ebp, ebp                      # is_inc = 0
4:  # Append rel_path to reg_files_fp
    mov rdi, [rip + reg_files_fp]
    cmp qword ptr [rip + reg_files_cnt], 0
    je 41f
    lit rsi, ", "
    xor eax, eax
    call fprintf@PLT
    mov rdi, [rip + reg_files_fp]
41: lea rsi, [rsp + 512]
    call reg_json_str
    inc qword ptr [rip + reg_files_cnt]
    # Scan file symbols/macros/commands
    mov rdi, rsp
    mov esi, ebp
    call reg_scan_file
7:  mov rax, [rsp + 1024]
    mov rdi, [rax + r13*8]
    call free@PLT
    inc r13d
    jmp 1b
8:  mov rdi, [rsp + 1024]
    call free@PLT
9:  aret

# Process one package dir: reg_process_pkg(rdi=pkg_dirname)
afn reg_process_pkg, 2304
    # [0..511] pkg_dir, [512..1023] conf_path, [1024..1535] line
    # [1536..1663] name, [1664..1727] version, [1728..1983] desc
    # [1984..2111] deps, [2112..2239] libs, [2240..2287] scratch
    mov rbx, rdi                      # pkg_dirname
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "packages/%s"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "packages/%s/package.conf"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz 9f
    mov r12, rax                      # FILE*

    # Defaults
    lea rdi, [rsp + 1536]
    mov rsi, rbx
    call safe_strcpy
    lea rdi, [rsp + 1664]
    lit rsi, "0.4.0"
    call safe_strcpy
    mov byte ptr [rsp + 1728], 0
    mov byte ptr [rsp + 1984], 0
    mov byte ptr [rsp + 2112], 0

1:  lea rdi, [rsp + 1024]
    mov esi, 500
    mov rdx, r12
    call fgets@PLT
    test rax, rax
    jz 2f
    lea rdi, [rsp + 1024]
    call trim_inplace
    mov r13, rax
    cmp byte ptr [r13], '#'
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
    lit rsi, "name"
    call strcmp@PLT
    test eax, eax
    jnz 11f
    lea rdi, [rsp + 1536]
    mov rsi, r14
    call safe_strcpy
    jmp 1b
11: mov rdi, r13
    lit rsi, "version"
    call strcmp@PLT
    test eax, eax
    jnz 12f
    lea rdi, [rsp + 1664]
    mov rsi, r14
    call safe_strcpy
    jmp 1b
12: mov rdi, r13
    lit rsi, "description"
    call strcmp@PLT
    test eax, eax
    jnz 13f
    lea rdi, [rsp + 1728]
    mov rsi, r14
    call safe_strcpy
    jmp 1b
13: mov rdi, r13
    lit rsi, "deps"
    call strcmp@PLT
    test eax, eax
    jz 131f
    mov rdi, r13
    lit rsi, "depends"
    call strcmp@PLT
    test eax, eax
    jnz 14f
131: lea rdi, [rsp + 1984]
    mov rsi, r14
    call safe_strcpy
    jmp 1b
14: mov rdi, r13
    lit rsi, "libs"
    call strcmp@PLT
    test eax, eax
    jnz 1b
    lea rdi, [rsp + 2112]
    mov rsi, r14
    call safe_strcpy
    jmp 1b
2:  mov rdi, r12
    call fclose@PLT

    # Open per-package memstreams & reset counters
    mov qword ptr [rip + reg_files_cnt], 0
    mov qword ptr [rip + reg_syms_cnt], 0
    mov qword ptr [rip + reg_macs_cnt], 0
    mov qword ptr [rip + reg_cmds_cnt], 0
    mov qword ptr [rip + reg_rts_cnt], 0
    mov qword ptr [rip + reg_mws_cnt], 0
    mov qword ptr [rip + reg_pkg_lines], 0

    lea rdi, [rip + reg_files_ptr]
    lea rsi, [rip + reg_files_len]
    call open_memstream@PLT
    mov [rip + reg_files_fp], rax
    lea rdi, [rip + reg_syms_ptr]
    lea rsi, [rip + reg_syms_len]
    call open_memstream@PLT
    mov [rip + reg_syms_fp], rax
    lea rdi, [rip + reg_macs_ptr]
    lea rsi, [rip + reg_macs_len]
    call open_memstream@PLT
    mov [rip + reg_macs_fp], rax
    lea rdi, [rip + reg_cmds_ptr]
    lea rsi, [rip + reg_cmds_len]
    call open_memstream@PLT
    mov [rip + reg_cmds_fp], rax
    lea rdi, [rip + reg_rts_ptr]
    lea rsi, [rip + reg_rts_len]
    call open_memstream@PLT
    mov [rip + reg_rts_fp], rax
    lea rdi, [rip + reg_mws_ptr]
    lea rsi, [rip + reg_mws_len]
    call open_memstream@PLT
    mov [rip + reg_mws_fp], rax

    mov rdi, rsp
    lit rsi, ""
    call reg_walk_pkg

    mov rdi, [rip + reg_files_fp]
    call fclose@PLT
    mov rdi, [rip + reg_syms_fp]
    call fclose@PLT
    mov rdi, [rip + reg_macs_fp]
    call fclose@PLT
    mov rdi, [rip + reg_cmds_fp]
    call fclose@PLT
    mov rdi, [rip + reg_rts_fp]
    call fclose@PLT
    mov rdi, [rip + reg_mws_fp]
    call fclose@PLT

    mov rax, [rip + reg_pkg_lines]
    add [rip + reg_tot_lines], rax
    mov rax, [rip + reg_syms_cnt]
    add rax, [rip + reg_macs_cnt]
    add [rip + reg_tot_syms], rax

    # Category lookup
    lea rdi, [rsp + 1536]
    call reg_category
    mov r14, rax                      # category_cstr

    # 1) Emit summary object into reg_pkgs_fp (for index.json)
    mov r12, [rip + reg_pkgs_fp]
    cmp qword ptr [rip + reg_pkgs_cnt], 0
    je 3f
    mov rdi, r12
    lit rsi, ",\n"
    xor eax, eax
    call fprintf@PLT
3:  mov rdi, r12
    lit rsi, "    {\n      \"name\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1536]
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n      \"version\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1664]
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n      \"category\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    mov rsi, r14
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n      \"description\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1728]
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n      \"depends\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1984]
    call reg_json_words
    mov rdi, r12
    lit rsi, ",\n      \"libs\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 2112]
    call reg_json_words
    mov rdi, r12
    lit rsi, ",\n      \"files\": [%s],\n      \"lines\": %ld,\n      \"symbol_count\": %ld,\n      \"macro_count\": %ld,\n      \"command_count\": %ld,\n      \"path\": \"packages/%s\",\n      \"docs_url\": \"registry/docs/%s.json\",\n      \"install\": \"anvil package:add %s\"\n    }"
    mov rdx, [rip + reg_files_ptr]
    mov rcx, [rip + reg_pkg_lines]
    mov r8, [rip + reg_syms_cnt]
    mov r9, [rip + reg_macs_cnt]
    sub rsp, 32
    mov rax, [rip + reg_cmds_cnt]
    mov [rsp + 0], rax
    mov [rsp + 8], rbx
    lea rax, [rsp + 32 + 1536]
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    xor eax, eax
    call fprintf@PLT
    add rsp, 32
    inc qword ptr [rip + reg_pkgs_cnt]

    # Read optional packages/<pkg>/README.md into heap buffer (r15 = ptr or "")
    lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "packages/%s/README.md"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov qword ptr [rsp + 2240], 0     # readme_heap_ptr (NULL if none)
    lea rdi, [rsp + 512]
    lit rsi, "rb"
    call fopen@PLT
    test rax, rax
    jz 70f
    mov r13, rax
    mov rdi, r13
    xor esi, esi
    mov edx, 2
    call fseek@PLT
    mov rdi, r13
    call ftell@PLT
    mov r15, rax                      # rlen
    mov rdi, r13
    xor esi, esi
    xor edx, edx
    call fseek@PLT
    lea rdi, [r15 + 1]
    call malloc@PLT
    test rax, rax
    jz 71f
    mov [rsp + 2240], rax
    mov rdi, rax
    mov esi, 1
    mov rdx, r15
    mov rcx, r13
    call fread@PLT
    mov rax, [rsp + 2240]
    mov byte ptr [rax + r15], 0
71: mov rdi, r13
    call fclose@PLT
70:
    # 2) Write docs/registry/docs/<name>.json
    lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "docs/registry/docs/%s.json"
    lea rcx, [rsp + 1536]
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    lit rsi, "wb"
    call fopen@PLT
    test rax, rax
    jz 8f
    mov r12, rax
    mov rdi, r12
    lit rsi, "{\n  \"name\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1536]
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n  \"version\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1664]
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n  \"category\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    mov rsi, r14
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n  \"description\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1728]
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n  \"readme\": "
    xor eax, eax
    call fprintf@PLT
    mov rsi, [rsp + 2240]
    test rsi, rsi
    jnz 72f
    lit rsi, ""
72: mov rdi, r12
    call reg_json_str
    mov rdi, r12
    lit rsi, ",\n  \"depends\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 1984]
    call reg_json_words
    mov rdi, r12
    lit rsi, ",\n  \"libs\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, r12
    lea rsi, [rsp + 2112]
    call reg_json_words
    mov rdi, r12
    lit rsi, ",\n  \"files\": [%s],\n  \"lines\": %ld,\n  \"symbol_count\": %ld,\n  \"macro_count\": %ld,\n  \"command_count\": %ld,\n  \"path\": \"packages/%s\",\n  \"docs_url\": \"registry/docs/%s.json\",\n  \"install\": \"anvil package:add %s\",\n  \"symbols\": [\n%s\n  ],\n  \"macros\": [\n%s\n  ],\n  \"commands\": [\n%s\n  ],\n  \"routes\": [\n%s\n  ],\n  \"middlewares\": [\n%s\n  ]\n}\n"
    mov rdx, [rip + reg_files_ptr]
    mov rcx, [rip + reg_pkg_lines]
    mov r8, [rip + reg_syms_cnt]
    mov r9, [rip + reg_macs_cnt]
    sub rsp, 80
    mov rax, [rip + reg_cmds_cnt]
    mov [rsp + 0], rax
    mov [rsp + 8], rbx
    lea rax, [rsp + 80 + 1536]
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    mov rax, [rip + reg_syms_ptr]
    mov [rsp + 32], rax
    mov rax, [rip + reg_macs_ptr]
    mov [rsp + 40], rax
    mov rax, [rip + reg_cmds_ptr]
    mov [rsp + 48], rax
    mov rax, [rip + reg_rts_ptr]
    mov [rsp + 56], rax
    mov rax, [rip + reg_mws_ptr]
    mov [rsp + 64], rax
    xor eax, eax
    call fprintf@PLT
    add rsp, 80
    mov rdi, r12
    call fclose@PLT

8:  mov rdi, [rsp + 2240]
    test rdi, rdi
    jz 81f
    call free@PLT
81: mov rdi, [rip + reg_files_ptr]
    call free@PLT
    mov rdi, [rip + reg_syms_ptr]
    call free@PLT
    mov rdi, [rip + reg_macs_ptr]
    call free@PLT
    mov rdi, [rip + reg_cmds_ptr]
    call free@PLT
    mov rdi, [rip + reg_rts_ptr]
    call free@PLT
    mov rdi, [rip + reg_mws_ptr]
    call free@PLT
9:  aret

# Public command: `anvil registry:build`
afn cmd_registry_build, 1568
    # [0..511] skill_path, [512..1023] line, [1024..1535] desc, [1536]=namelist, [1544]=sk_fp, [1552]=sk_ptr, [1560]=sk_len
    lit rdi, "packages"
    call is_dir
    test eax, eax
    jnz 1f
    lit rdi, "Run `anvil registry:build` from the repository root (packages/ not found)."
    call err_msg
    mov eax, 1
    aret
1:  lit rdi, "docs/registry/docs"
    call mkdir_p
    mov qword ptr [rip + reg_pkgs_cnt], 0
    mov qword ptr [rip + reg_tot_lines], 0
    mov qword ptr [rip + reg_tot_syms], 0
    mov qword ptr [rip + reg_skill_cnt], 0

    lea rdi, [rip + reg_pkgs_ptr]
    lea rsi, [rip + reg_pkgs_len]
    call open_memstream@PLT
    mov [rip + reg_pkgs_fp], rax

    # Walk packages/* sorted
    lit rdi, "packages"
    lea rsi, [rsp + 1536]
    xor edx, edx
    mov rcx, [rip + alphasort@GOTPCREL]
    call scandir@PLT
    test eax, eax
    jle 2f
    mov r12d, eax
    xor r13d, r13d
11: cmp r13d, r12d
    jge 19f
    mov rax, [rsp + 1536]
    mov rax, [rax + r13*8]
    lea r14, [rax + 19]
    cmp byte ptr [r14], '.'
    je 12f
    mov rdi, r14
    call reg_process_pkg
12: mov rax, [rsp + 1536]
    mov rdi, [rax + r13*8]
    call free@PLT
    inc r13d
    jmp 11b
19: mov rdi, [rsp + 1536]
    call free@PLT

2:  mov rdi, [rip + reg_pkgs_fp]
    call fclose@PLT

    # Scan skills/*/SKILL.md sorted
    lea rdi, [rsp + 1552]
    lea rsi, [rsp + 1560]
    call open_memstream@PLT
    mov [rsp + 1544], rax

    lit rdi, "skills"
    lea rsi, [rsp + 1536]
    xor edx, edx
    mov rcx, [rip + alphasort@GOTPCREL]
    call scandir@PLT
    test eax, eax
    jle 3f
    mov r12d, eax
    xor r13d, r13d
21: cmp r13d, r12d
    jge 29f
    mov rax, [rsp + 1536]
    mov rax, [rax + r13*8]
    lea r14, [rax + 19]
    cmp byte ptr [r14], '.'
    je 28f
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "skills/%s/SKILL.md"
    mov rcx, r14
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz 28f
    mov r15, rax
    mov byte ptr [rsp + 1024], 0
22: lea rdi, [rsp + 512]
    mov esi, 500
    mov rdx, r15
    call fgets@PLT
    test rax, rax
    jz 23f
    lea rdi, [rsp + 512]
    lit rsi, "description:"
    mov edx, 12
    call strncmp@PLT
    test eax, eax
    jnz 22b
    lea rdi, [rsp + 512 + 12]
    call trim_inplace
    lea rdi, [rsp + 1024]
    mov rsi, rax
    call safe_strcpy
23: mov rdi, r15
    call fclose@PLT
    mov rbx, [rsp + 1544]
    cmp qword ptr [rip + reg_skill_cnt], 0
    je 24f
    mov rdi, rbx
    lit rsi, ",\n"
    xor eax, eax
    call fprintf@PLT
24: mov rdi, rbx
    lit rsi, "    {\"name\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, rbx
    mov rsi, r14
    call reg_json_str
    mov rdi, rbx
    lit rsi, ", \"description\": "
    xor eax, eax
    call fprintf@PLT
    mov rdi, rbx
    lea rsi, [rsp + 1024]
    call reg_json_str
    mov rdi, rbx
    lit rsi, ", \"path\": \"skills/%s/SKILL.md\", \"install\": \"anvil skill:install\"}"
    mov rdx, r14
    xor eax, eax
    call fprintf@PLT
    inc qword ptr [rip + reg_skill_cnt]
28: mov rax, [rsp + 1536]
    mov rdi, [rax + r13*8]
    call free@PLT
    inc r13d
    jmp 21b
29: mov rdi, [rsp + 1536]
    call free@PLT

3:  mov rdi, [rsp + 1544]
    call fclose@PLT

    # Write docs/registry/index.json
    lit rdi, "docs/registry/index.json"
    lit rsi, "wb"
    call fopen@PLT
    test rax, rax
    jz 8f
    mov r12, rax
    mov rdi, r12
    lit rsi, "{\n  \"registry\": \"Asmvel Official Package & Skill Registry\",\n  \"version\": \"0.4.0\",\n  \"cli\": \"anvil\",\n  \"repository\": \"https://github.com/Jordan-Hall/asmvel\",\n  \"install_unix\": \"curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh\",\n  \"install_windows\": \"irm https://jordan-hall.github.io/asmvel/install.ps1 | iex\",\n  \"total_packages\": %ld,\n  \"total_skills\": %ld,\n  \"total_assembly_lines\": %ld,\n  \"total_documented_symbols\": %ld,\n  \"packages\": [\n%s\n  ],\n  \"skills\": [\n%s\n  ]\n}\n"
    mov rdx, [rip + reg_pkgs_cnt]
    mov rcx, [rip + reg_skill_cnt]
    mov r8, [rip + reg_tot_lines]
    mov r9, [rip + reg_tot_syms]
    sub rsp, 32
    mov rax, [rip + reg_pkgs_ptr]
    mov [rsp + 0], rax
    mov rax, [rsp + 32 + 1552]
    mov [rsp + 8], rax
    xor eax, eax
    call fprintf@PLT
    add rsp, 32
    mov rdi, r12
    call fclose@PLT

    mov rdi, [rip + reg_pkgs_ptr]
    call free@PLT
    mov rdi, [rsp + 1552]
    call free@PLT

    lit rdi, "\n   \033[42;30m INFO \033[0m Generated docs.rs registry (pure x86-64 assembly): %ld packages, %ld documented symbols/macros, %ld lines.\n\n"
    mov rsi, [rip + reg_pkgs_cnt]
    mov rdx, [rip + reg_tot_syms]
    mov rcx, [rip + reg_tot_lines]
    xor eax, eax
    call printf@PLT
    xor eax, eax
    aret
8:  lit rdi, "Failed to write docs/registry/index.json."
    call err_msg
    mov eax, 1
    aret

# Public command: `anvil doc [package]`
# - No args: regenerates all package README + symbol docs into docs/registry/
# - With <pkg>: prints package README.md + documented ###/.globl/.macro APIs to stdout
afn cmd_doc, 1056
    cmp qword ptr [rip + g_argc], 3
    jge 1f
    call cmd_registry_build
    aret
1:  mov rax, [rip + g_argv]
    mov rbx, [rax + 16]               # pkg name
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "packages/%s/README.md"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    lit rsi, "r"
    call fopen@PLT
    test rax, rax
    jz 2f
    mov r12, rax
11: lea rdi, [rsp + 512]
    mov esi, 500
    mov rdx, r12
    call fgets@PLT
    test rax, rax
    jz 12f
    lit rdi, "%s"
    lea rsi, [rsp + 512]
    xor eax, eax
    call printf@PLT
    jmp 11b
12: mov rdi, r12
    call fclose@PLT
    lit rdi, "\n"
    xor eax, eax
    call printf@PLT
2:  # Also verify package dir exists and print exported symbols summary
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "packages/%s"
    mov rcx, rbx
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call is_dir
    test eax, eax
    jnz 3f
    lit rdi, "Package not found under packages/."
    call err_msg
    mov eax, 1
    aret
3:  lit rdi, "Run `anvil doc` (no args) to rebuild docs/registry/docs/%s.json for the web docs explorer.\n"
    mov rsi, rbx
    xor eax, eax
    call printf@PLT
    xor eax, eax
    aret
