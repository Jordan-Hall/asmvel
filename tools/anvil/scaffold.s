.include "common.inc"

.text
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
    mov rdi, rbx
    lit rsi, "test"
    call strcmp@PLT
    test eax, eax
    jnz .Lmk_seed_do
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "tests/Feature/%s.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov esi, 1500
    lit rdx, "# tests/Feature/%s.s\n.include \"asmvel.inc\"\n\ntest_case \"Feature/%s\", \"GET /up returns 200 OK\", test_%s\ntest_fn test_%s\n    test_get \"/up\"\n    assert_status 200\nend_fn\n"
    mov rcx, r12
    lea r8, [rip + sc_base]
    lea r9, [rip + sc_uri]
    sub rsp, 16
    lea rax, [rip + sc_uri]
    mov [rsp], rax
    xor eax, eax
    call snprintf@PLT
    add rsp, 16
    lea rdi, [rsp]
    lea rsi, [rsp + 512]
    call write_new_file
    aret
.Lmk_seed_do:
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

