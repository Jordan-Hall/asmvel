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
    # Skip `tests` subdirectories unless building in test mode (`anvil test` / `anvil test:unit`)
    mov rdi, r13
    lit rsi, "tests"
    call strcmp@PLT
    test eax, eax
    jnz 22f
    cmp qword ptr [rip + g_include_tests], 0
    je 1b
22: mov rdi, rsp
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
    call safe_strcpy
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
    call safe_strcpy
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

# Find resolved directory of a package named rdi -> copy into rsi[PATH_MAX], eax=1 found / 0 missing
afn find_resolved_pkg_dir
    mov rbx, rdi
    mov r12, rsi
    xor r13d, r13d
1:  cmp r13, [rip + pkg_count]
    jae 8f
    imul rax, r13, PKG_NAME_MAX
    lea rdi, [rip + pkg_names]
    add rdi, rax
    mov rsi, rbx
    call strcmp@PLT
    test eax, eax
    jz 2f
    inc r13
    jmp 1b
2:  imul rax, r13, PATH_MAX
    lea rsi, [rip + pkg_dirs]
    add rsi, rax
    mov rdi, r12
    call safe_strcpy
    mov eax, 1
    aret
8:  xor eax, eax
    aret

# Native cross-target build dispatcher for all non-x86_64 pal-<target> packages!
# build_cross_target() -> eax = 0 ok / 1 fail
afn build_cross_target, 3072
    # [0..511] pal_dir, [512..1023] pal_pkg_name, [1024..3071] cmd_buf
    lea rdi, [rsp + 512]
    mov esi, 512
    lit rdx, "pal-%s"
    lea rcx, [rip + g_target]
    xor eax, eax
    call snprintf@PLT
    lea rdi, [rsp + 512]
    mov rsi, rsp
    call find_resolved_pkg_dir
    test eax, eax
    jnz 1f
    lit rdi, "Target package not found (check `anvil target:list`)."
    call err_msg
    mov eax, 1
    aret
1:  # Dispatch by g_target
    lea rbx, [rip + g_target]
    # 1) avr (8-bit Arduino Uno / ATmega328P)
    mov rdi, rbx
    lit rsi, "avr"
    call strcmp@PLT
    test eax, eax
    jnz 11f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/avr && avr-as -mmcu=atmega328p --fatal-warnings '%s/pal.s' -o build/avr/pal.o && avr-as -mmcu=atmega328p --fatal-warnings '%s/runtime.s' -o build/avr/runtime.o && avr-ld -m avr5 -e main build/avr/pal.o build/avr/runtime.o -o build/avr/app.elf && avr-size build/avr/app.elf"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
11: # 2) cortex-m (32-bit ARM Cortex-M0+ Thumb-2)
    mov rdi, rbx
    lit rsi, "cortex-m"
    call strcmp@PLT
    test eax, eax
    jnz 12f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/cortex-m && arm-none-eabi-as -mcpu=cortex-m0plus -mthumb --fatal-warnings '%s/pal.s' -o build/cortex-m/pal.o && arm-none-eabi-as -mcpu=cortex-m0plus -mthumb --fatal-warnings '%s/runtime.s' -o build/cortex-m/runtime.o && arm-none-eabi-ld -e Reset_Handler build/cortex-m/pal.o build/cortex-m/runtime.o -o build/cortex-m/app.elf && arm-none-eabi-size build/cortex-m/app.elf"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
12: # 3) riscv32 (32-bit RISC-V RV32IMAC)
    mov rdi, rbx
    lit rsi, "riscv32"
    call strcmp@PLT
    test eax, eax
    jnz 13f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/riscv32 && riscv64-linux-gnu-as -march=rv32imac -mabi=ilp32 --fatal-warnings '%s/pal.s' -o build/riscv32/pal.o && riscv64-linux-gnu-as -march=rv32imac -mabi=ilp32 --fatal-warnings '%s/runtime.s' -o build/riscv32/runtime.o && riscv64-linux-gnu-ld -m elf32lriscv -e _start build/riscv32/pal.o build/riscv32/runtime.o -o build/riscv32/app.elf && riscv64-linux-gnu-size build/riscv32/app.elf"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
13: # 4) wasm32 (Pure WebAssembly 1.0)
    mov rdi, rbx
    lit rsi, "wasm32"
    call strcmp@PLT
    test eax, eax
    jnz 14f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/wasm32 && wat2wasm '%s/pal.wat' -o build/wasm32/pal.wasm && wat2wasm '%s/runtime.wat' -o build/wasm32/app.wasm && ls -lh build/wasm32/pal.wasm build/wasm32/app.wasm"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
14: # 5) embedded (Freestanding <64K AV_EMBEDDED or <8K AV_TINY static SRAM)
    mov rdi, rbx
    lit rsi, "embedded"
    call strcmp@PLT
    test eax, eax
    jnz 15f
    lit r12, "AV_EMBEDDED=1"
    lea rdi, [rip + g_profile]
    lit rsi, "tiny"
    call strcmp@PLT
    test eax, eax
    jnz 141f
    lit r12, "AV_TINY=1"
141: lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/embedded && for f in '%s/pal.s' '%s/runtime.s' '%s/core.s' '%s/../http/http.s' '%s/../http/http_date.s' '%s/../http/router.s'; do as -I '%s' --defsym %s --fatal-warnings \"$f\" -o \"build/embedded/$(basename \"$f\" .s).o\" || exit 1; done && size build/embedded/*.o"
    mov rcx, rsp
    mov r8, rsp
    lea r9, [rip + core_inc_dir]
    # pass extra printf args on stack cleanly via sub/add
    sub rsp, 48
    lea rax, [rip + core_inc_dir]
    mov [rsp + 0], rax
    mov [rsp + 8], rax
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    mov [rsp + 32], r12
    xor eax, eax
    call snprintf@PLT
    add rsp, 48
    jmp .Lbct_run
15: # 6) linux-aarch64
    mov rdi, rbx
    lit rsi, "linux-aarch64"
    call strcmp@PLT
    test eax, eax
    jnz 16f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/linux-aarch64 && aarch64-linux-gnu-gcc -static -no-pie -Wl,-s '%s/pal.s' '%s/runtime.s' -o build/linux-aarch64/app"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
16: # 7) linux-riscv64
    mov rdi, rbx
    lit rsi, "linux-riscv64"
    call strcmp@PLT
    test eax, eax
    jnz 17f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/linux-riscv64 && riscv64-linux-gnu-gcc -static -no-pie -Wl,-s '%s/pal.s' '%s/runtime.s' -o build/linux-riscv64/app"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
17: # 8) linux-armhf
    mov rdi, rbx
    lit rsi, "linux-armhf"
    call strcmp@PLT
    test eax, eax
    jnz 18f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/linux-armhf && arm-linux-gnueabihf-gcc -static -no-pie -Wl,-s '%s/pal.s' '%s/runtime.s' -o build/linux-armhf/app"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
18: # 9) linux-ppc64le
    mov rdi, rbx
    lit rsi, "linux-ppc64le"
    call strcmp@PLT
    test eax, eax
    jnz 19f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/linux-ppc64le && powerpc64le-linux-gnu-gcc -static -no-pie -Wl,-s '%s/pal.s' '%s/runtime.s' -o build/linux-ppc64le/app"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
19: # 10) linux-s390x
    mov rdi, rbx
    lit rsi, "linux-s390x"
    call strcmp@PLT
    test eax, eax
    jnz 20f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/linux-s390x && s390x-linux-gnu-gcc -static -no-pie -Wl,-s '%s/pal.s' '%s/runtime.s' -o build/linux-s390x/app"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
20: # 11) macos-arm64
    mov rdi, rbx
    lit rsi, "macos-arm64"
    call strcmp@PLT
    test eax, eax
    jnz 21f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/macos-arm64 && clang -arch arm64 '%s/pal.s' '%s/runtime.s' -o build/macos-arm64/app"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
21: # 12) macos-x86_64
    mov rdi, rbx
    lit rsi, "macos-x86_64"
    call strcmp@PLT
    test eax, eax
    jnz 22f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/macos-x86_64 && clang -arch x86_64 '%s/pal.s' '%s/runtime.s' -o build/macos-x86_64/app"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
22: # 13) windows-x86_64
    mov rdi, rbx
    lit rsi, "windows-x86_64"
    call strcmp@PLT
    test eax, eax
    jnz 23f
    lea rdi, [rsp + 1024]
    mov esi, 2048
    lit rdx, "mkdir -p build/windows-x86_64 && gcc -Wl,-s '%s/pal.s' '%s/runtime.s' -lws2_32 -lbcrypt -o build/windows-x86_64/app.exe"
    mov rcx, rsp
    mov r8, rsp
    xor eax, eax
    call snprintf@PLT
    jmp .Lbct_run
23: lit rdi, "Unsupported target. Run `anvil target:list` to see all 14 supported targets."
    call err_msg
    mov eax, 1
    aret
.Lbct_run:
    lea rdi, [rsp + 1024]
    call system@PLT
    test eax, eax
    jz 9f
    lit rdi, "Cross-target build failed (ensure the target cross-assembler/toolchain is installed)."
    call err_msg
    mov eax, 1
    aret
9:  xor eax, eax
    aret

# ================================================================== build ==
# cmd_build() -> eax = 0 ok / 1 fail
afn cmd_build, 640
    # [0..511] inc_path, [512..639] as_argv[12]
    call resolve_manifest
    # If g_target != "linux-x86_64", dispatch directly to cross-target builder!
    lea rdi, [rip + g_target]
    lit rsi, "linux-x86_64"
    call strcmp@PLT
    test eax, eax
    jz .Lcb_host
    call build_cross_target
    aret
.Lcb_host:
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
2:  # 2) Collect .s from app/, routes/, optional tests/ (during `anvil test`), and AOT views
    lit rdi, "app"
    call collect_s_dir
    lit rdi, "routes"
    call collect_s_dir
    cmp qword ptr [rip + g_include_tests], 0
    jne 21f
    lit rdi, "ASMVEL_TESTS"
    call getenv@PLT
    test rax, rax
    jz 22f
    cmp byte ptr [rax], '1'
    jne 22f
21: lit rdi, "tests"
    call collect_s_dir
22: lit rdi, "storage/framework/views/compiled_views.s"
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
    call safe_strcpy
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
    # Check mtimes (always reassemble when --debug is requested so DWARF info is emitted)
    cmp qword ptr [rip + g_cli_debug], 0
    jne 41f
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
41: # Invoke: as -I <core_inc_dir> [--defsym AV_TINY=1|AV_EMBEDDED=1] --fatal-warnings <src> -o <obj>
    lit rax, "as"
    mov [rsp + 512], rax
    lit rax, "-I"
    mov [rsp + 520], rax
    lea rax, [rip + core_inc_dir]
    mov [rsp + 528], rax
    mov r15d, 3                       # argc cursor in [rsp + 512 + r15*8]
    lea rdi, [rip + g_profile]
    lit rsi, "tiny"
    call strcmp@PLT
    test eax, eax
    jnz 4101f
    lit rax, "--defsym"
    mov [rsp + 512 + r15*8], rax
    inc r15
    lit rax, "AV_TINY=1"
    mov [rsp + 512 + r15*8], rax
    inc r15
    jmp 4102f
4101: lea rdi, [rip + g_profile]
    lit rsi, "embedded"
    call strcmp@PLT
    test eax, eax
    jnz 4102f
    lit rax, "--defsym"
    mov [rsp + 512 + r15*8], rax
    inc r15
    lit rax, "AV_EMBEDDED=1"
    mov [rsp + 512 + r15*8], rax
    inc r15
4102: # Emit DWARF debug info (-g) when --debug or ASMVEL_DEBUG=1
    cmp qword ptr [rip + g_cli_debug], 0
    jne 4103f
    lit rdi, "ASMVEL_DEBUG"
    call getenv@PLT
    test rax, rax
    jz 4104f
    cmp byte ptr [rax], '1'
    jne 4104f
4103: lit rax, "-g"
    mov [rsp + 512 + r15*8], rax
    inc r15
4104: lit rax, "--fatal-warnings"
    mov [rsp + 512 + r15*8], rax
    inc r15
    mov [rsp + 512 + r15*8], rbx
    inc r15
    lit rax, "-o"
    mov [rsp + 512 + r15*8], rax
    inc r15
    mov [rsp + 512 + r15*8], r14
    inc r15
    mov qword ptr [rsp + 512 + r15*8], 0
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

5:  # 4) Link build/app if any .o rebuilt, testing mode active, or build/app missing
    cmp qword ptr [rip + g_include_tests], 0
    jne 51f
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
    # If --debug or ASMVEL_DEBUG=1, omit -s so DWARF & symbols stay intact for gdb/lldb
    cmp qword ptr [rip + g_cli_debug], 0
    jne 510f
    lit rdi, "ASMVEL_DEBUG"
    call getenv@PLT
    test rax, rax
    jz 511f
    cmp byte ptr [rax], '1'
    jne 511f
510: lit rax, "-Wl,--gc-sections,--as-needed,--build-id=none,-z,noseparate-code"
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


# ====================================================== view:clear ==
# (cmd_view_cache lives in tools/anvil/viewc.s - pure x86-64 AOT compiler)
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

