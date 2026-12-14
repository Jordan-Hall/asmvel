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
    call safe_strcpy
    jmp 2f
1:  lea rdi, [rip + sc_base]
    mov rsi, rbx
    call safe_strcpy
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
    call safe_strcpy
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
    call safe_strcpy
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

# =============================================================== anvil new ==
# cmd_new() — scaffolds a complete ready-to-run Asmvel project in <name>/
# Supports optional `--starter=api|fullstack|inertia|grpc|surreal`
afn cmd_new, 2048
    # [0..511] path, [512..2047] content
    cmp qword ptr [rip + g_argc], 3
    jge 1f
    lit rdi, "Usage: anvil new <project-name> [--starter=api|fullstack|inertia|grpc|surreal]"
    call err_msg
    mov eax, 1
    aret
1:  mov rax, [rip + g_argv]
    mov r12, [rax + 16]               # project name
    lit r13, "api"                    # default starter template
    cmp qword ptr [rip + g_argc], 4
    jl .Lnew_go
    mov r14, [rax + 24]
    mov rdi, r14
    lit rsi, "--starter="
    mov edx, 10
    call strncmp@PLT
    test eax, eax
    jnz .Lnew_go
    lea r13, [r14 + 10]
.Lnew_go:
    # Choose package list based on starter template (r14 = manifest text)
    lit r14, "# Asmvel API starter — run `anvil package:sync` or `anvil serve`\nframework_git = https://github.com/Jordan-Hall/asmvel.git\ntarget = linux-x86_64\nprofile = release\npackages = pal core http database surreal validation telemetry testing console\n"
    mov rdi, r13
    lit rsi, "fullstack"
    call strcmp@PLT
    test eax, eax
    jnz 11f
    lit r14, "# Asmvel Fullstack starter (Blade AOT views + Auth + Queue + Mail + S3 Storage)\nframework_git = https://github.com/Jordan-Hall/asmvel.git\ntarget = linux-x86_64\nprofile = release\npackages = pal core crypto tls http database view auth validation cache queue events mail lang storage telemetry testing console\n"
    jmp 15f
11: mov rdi, r13
    lit rsi, "inertia"
    call strcmp@PLT
    test eax, eax
    jnz 12f
    lit r14, "# Asmvel Inertia.js v2 starter (React/Vue/Svelte SPA without an API layer)\nframework_git = https://github.com/Jordan-Hall/asmvel.git\ntarget = linux-x86_64\nprofile = release\npackages = pal core crypto http database view auth validation inertia telemetry testing console\n"
    jmp 15f
12: mov rdi, r13
    lit rsi, "grpc"
    call strcmp@PLT
    test eax, eax
    jnz 13f
    lit r14, "# Asmvel gRPC + HTTP/2 + Protobuf v3 starter\nframework_git = https://github.com/Jordan-Hall/asmvel.git\ntarget = linux-x86_64\nprofile = release\npackages = pal core crypto tls http rpc telemetry testing console\n"
    jmp 15f
13: mov rdi, r13
    lit rsi, "surreal"
    call strcmp@PLT
    test eax, eax
    jnz 15f
    lit r14, "# Asmvel SurrealDB v3/v4 + AI + OpenTelemetry starter\nframework_git = https://github.com/Jordan-Hall/asmvel.git\ntarget = linux-x86_64\nprofile = release\npackages = pal core crypto http surreal ai telemetry testing console\n"
15: # 1) <name>/asmvel.packages
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "%s/asmvel.packages"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    mov rsi, r14
    call write_new_file

    # 2) <name>/.env
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "%s/.env"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lit rsi, "APP_NAME=AsmvelApp\nAPP_ENV=local\nPORT=8000\nDB_CONNECTION=sqlite\nDB_DATABASE=database/database.sqlite\nSURREAL_URL=http://127.0.0.1:8000\nSURREAL_NS=app\nSURREAL_DB=main\n"
    call write_new_file

    # 3) <name>/routes/api.s
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "%s/routes/api.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lit rsi, "# routes/api.s — HTTP routes for your new Asmvel app\n.include \"asmvel.inc\"\n\nroute \"GET\", \"/\", HomeController_index, \"home\"\nroute_group \"/api\"\n    route \"GET\", \"/hello/{name}\", HomeController_hello, \"api.hello\"\nend_group\n"
    call write_new_file

    # 4) <name>/app/Controllers/HomeController.s
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "%s/app/Controllers/HomeController.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lit rsi, "# app/Controllers/HomeController.s\n.include \"asmvel.inc\"\n\ncontroller_fn HomeController_index\n    respond_json\n    json_obj\n        json_field_lit \"app\", \"Asmvel\"\n        json_field_lit \"status\", \"running\"\n    json_end\nend_fn\n\ncontroller_fn HomeController_hello\n    param \"name\"\n    mov r12, rax\n    mov r13, rdx\n    respond_json\n    json_obj\n        json_field_lit \"greeting\", \"Hello from bare metal\"\n        json_field_str \"name\", r12, r13\n    json_end\nend_fn\n"
    call write_new_file

    # 5) <name>/tests/Feature/HomeTest.s
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "%s/tests/Feature/HomeTest.s"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lit rsi, "# tests/Feature/HomeTest.s\n.include \"asmvel.inc\"\n\ntest_case \"Feature/Home\", \"GET /api/hello/World returns 200 JSON\", test_home_hello\ntest_fn test_home_hello\n    test_get_json \"/api/hello/World\"\n    assert_status 200\n    assert_ctype \"application/json\"\n    assert_body_contains \"World\"\nend_fn\n"
    call write_new_file

    # 6) <name>/.gitignore
    lea rdi, [rsp]
    mov esi, 512
    lit rdx, "%s/.gitignore"
    mov rcx, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp]
    lit rsi, "build/\n.asmvel/\ndatabase/*.sqlite*\nstorage/logs/\n"
    call write_new_file

    lea rdi, [rsp + 512]
    mov esi, 1024
    lit rdx, "Created new Asmvel (%s) app in %s/ — next: cd %s && anvil test:unit && anvil dev"
    mov rcx, r13
    mov r8, r12
    mov r9, r12
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    call info_msg
    xor eax, eax
    aret

# ============================================================ anvil doctor ==
# cmd_doctor() — inspects native toolchains, cross-assemblers & libraries
afn cmd_doctor
    lit rdi, "\n  Asmvel Environment Doctor (v1.0.0 — Production Ready)\n  =====================================================\n"
    xor eax, eax
    call printf@PLT
    lit rdi, "for t in as ld gcc aarch64-linux-gnu-gcc riscv64-linux-gnu-gcc arm-linux-gnueabihf-gcc powerpc64le-linux-gnu-gcc s390x-linux-gnu-gcc avr-as arm-none-eabi-as wat2wasm clang; do if command -v \"$t\" >/dev/null 2>&1; then printf '  [OK]   %-28s %s\\n' \"$t\" \"$(command -v $t)\"; else printf '  [MISS] %-28s (optional cross-target)\\n' \"$t\"; fi; done; printf '\\n  [Runtime Codecs & Security]\\n'; for lib in libsqlite3.so libz.so libdeflate.so libzstd.so libbrotlienc.so libssl.so; do ldconfig -p 2>/dev/null | grep -q \"$lib\" && printf '  [OK]   %-28s available\\n' \"$lib\" || printf '  [OPT]  %-28s (graceful fallback active)\\n' \"$lib\"; done; printf '\\n  [Project & Safety]\\n'; [ -f asmvel.packages ] && printf '  [OK]   asmvel.packages present\\n' || printf '  [INFO] No asmvel.packages in current directory\\n'; [ -f asmvel.lock ] && printf '  [OK]   asmvel.lock present\\n' || printf '  [INFO] No asmvel.lock yet (run: anvil package:lock)\\n'; printf '  [TIP]  Run `anvil check --strict` and `make test-fuzz` before release.\\n\\n'"
    call system@PLT
    xor eax, eax
    aret

# =============================================================== anvil dev ==
# cmd_dev() — hot-reload development server (watches app/ & routes/ every 1s)
afn cmd_dev
    lit rdi, "Starting Asmvel hot-reload dev server (watching app/ and routes/)..."
    call info_msg
    call cmd_build
    test eax, eax
    jnz 9f
    lit rdi, "sh -c 'trap \"kill $PID 2>/dev/null; exit 0\" INT TERM; ./build/app serve & PID=$!; LAST=$(find app routes resources -type f 2>/dev/null -printf \"%T@\\n\" | sort | tail -n 1); while true; do sleep 1; CUR=$(find app routes resources -type f 2>/dev/null -printf \"%T@\\n\" | sort | tail -n 1); if [ \"$CUR\" != \"$LAST\" ]; then LAST=\"$CUR\"; echo \"\\n  [dev] Change detected — rebuilding...\"; kill $PID 2>/dev/null; wait $PID 2>/dev/null; anvil build && ./build/app serve & PID=$!; fi; done'"
    call system@PLT
    xor eax, eax
9:  aret


