# app/Console/Commands/Inspire.s - a user-defined console command (php artisan inspire)
.include "asmvel.inc"

command "inspire", cmd_inspire, "Display an inspiring quote"

.section .rodata
.balign 8
quotes:
    .quad q1, q2, q3, q4, q5
q1: .asciz "Simplicity is the ultimate sophistication. - Leonardo da Vinci\n"
q2: .asciz "Well begun is half done. - Aristotle\n"
q3: .asciz "Nothing is impossible, the word itself says 'I'm possible'! - Audrey Hepburn\n"
q4: .asciz "Smile, breathe, and go slowly. - Thich Nhat Hanh\n"
q5: .asciz "Act only according to that maxim whereby you can, at the same time, will that it should become a universal law. - Immanuel Kant\n"

.text
action cmd_inspire
    sub rsp, 8
    call av_now
    xor edx, edx
    mov ecx, 5
    div rcx
    lea rax, [rip + quotes]
    mov rdi, [rax + rdx*8]
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret
