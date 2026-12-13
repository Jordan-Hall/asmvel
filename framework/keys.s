# keys.s - key:generate, and encrypt / decrypt helpers for the Crypt payloads
.include "asmvel.inc"

command "key:generate", cmd_key_generate, "Set the application key in .env [--show] [--force]"
command "encrypt", cmd_encrypt, "Encrypt a string with APP_KEY (Crypt::encryptString)"
command "decrypt", cmd_decrypt, "Decrypt a Crypt::encryptString payload"

.text
action cmd_key_generate
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    call av_generate_key
    mov rbx, rax
    mov r12, rdx
    cstr rdi, "--show"
    call av_option
    test rax, rax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
1:  # production + an existing key needs --force (rotating it breaks sessions/payloads)
    cstr rdi, "APP_KEY"
    call av_env
    test rdx, rdx
    jz 2f
    cstr rdi, "APP_ENV"
    call av_env
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "production"
    mov ecx, 10
    call av_streq
    test eax, eax
    jz 2f
    cstr rdi, "--force"
    call av_option
    test rax, rax
    jnz 2f
    cstr rdi, "\n   ERROR  Application in production: an APP_KEY is already set. Use --force to replace it.\n\n"
    call av_print_cstr
    mov eax, 1
    jmp 9f
2:  lea rdi, [rip + env_path]
    call av_read_file
    mov r13, rax                      # may be 0: no .env yet
    mov r14, rdx
    mov [rsp], rdx                    # original length
    call av_sb_reset
    xor r15d, r15d                    # replaced?
    test r13, r13
    jz 6f
3:  test r14, r14                     # for each line
    jz 6f
    mov rdi, r13
    mov rcx, r14
    mov al, 10
    repne scasb
    mov rdx, rdi
    sub rdx, r13                      # line length incl. LF (or the rest)
    push rdx
    sub rsp, 8
    mov rdi, r13
    mov rsi, rdx
    cstr rdx, "APP_KEY="
    call av_starts_with
    add rsp, 8
    pop rdx
    test eax, eax
    jz 4f
    test r15d, r15d
    jnz 5f                            # drop duplicate APP_KEY lines
    push rdx
    sub rsp, 8
    call put_key
    add rsp, 8
    pop rdx
    mov r15d, 1
    jmp 5f
4:  push rdx
    sub rsp, 8
    mov rdi, r13
    mov rsi, rdx
    call av_sb_mem
    add rsp, 8
    pop rdx
5:  add r13, rdx
    sub r14, rdx
    jmp 3b
6:  test r15d, r15d
    jnz 7f
    test r13, r13
    jz 61f
    cmp qword ptr [rsp], 0
    je 61f
    cmp byte ptr [r13 - 1], 10        # r13 is now the end of the file
    je 61f
    mov edi, 10
    call av_sb_char
61: call put_key
7:  call av_sb_finish
    mov rsi, rax
    lea rdi, [rip + env_path]
    call av_write_file
    test rax, rax
    jnz 8f
    cstr rdi, "\n   INFO  Application key set successfully.\n\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
8:  cstr rdi, "\n   ERROR  Unable to write .env\n\n"
    call av_print_cstr
    mov eax, 1
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# append "APP_KEY=<rbx,r12>\n" to the string builder
put_key:
    sub rsp, 8
    cstr rdi, "APP_KEY="
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    mov edi, 10
    call av_sb_char
    add rsp, 8
    ret

action cmd_encrypt
    sub rsp, 8
    mov edi, 2
    call av_arg_n
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    call av_encrypt
    mov rdi, rax
    mov rsi, rdx
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret
8:  cstr rdi, "usage: encrypt <string>\n"
    call av_print_cstr
    mov eax, 1
    add rsp, 8
    ret

action cmd_decrypt
    sub rsp, 8
    mov edi, 2
    call av_arg_n
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    call av_decrypt
    test rax, rax
    jz 7f
    mov rdi, rax
    mov rsi, rdx
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret
7:  cstr rdi, "The payload is invalid.\n"
    call av_print_cstr
    mov eax, 1
    add rsp, 8
    ret
8:  cstr rdi, "usage: decrypt <payload>\n"
    call av_print_cstr
    mov eax, 1
    add rsp, 8
    ret

.section .rodata
env_path: .asciz ".env"
