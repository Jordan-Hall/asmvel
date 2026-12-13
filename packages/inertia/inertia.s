# ============================================================================
#  inertia.s - Official Inertia.js v1/v2 Server Protocol (packages/inertia)
#
#  Implements the complete Inertia.js protocol specification in x86-64 asm:
#    - Initial visit -> HTML5 page with <div id="app" data-page="{...}"></div>
#    - X-Inertia: true visit -> JSON page object + X-Inertia: true + Vary: X-Inertia
#    - Asset version mismatch on GET -> 409 Conflict + X-Inertia-Location: <url>
#    - Partial reloads (X-Inertia-Partial-Component + X-Inertia-Partial-Data)
#    - PUT / PATCH / DELETE 302 redirect -> automatic 303 See Other (av_mw_inertia)
# ============================================================================
.include "asmvel.inc"

global_middleware av_mw_inertia

.text

# Global Inertia middleware:
#  1) On GET with X-Inertia: true and mismatched X-Inertia-Version -> 409 + X-Inertia-Location
#  2) After downstream handler: converts 302 -> 303 on PUT/PATCH/DELETE with X-Inertia: true
.globl av_mw_inertia
av_mw_inertia:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov rbx, rdi                      # next
    # Check X-Inertia: true
    cstr rdi, "X-Inertia"
    call av_header
    test rax, rax
    jz .Lmi_pass
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "true"
    mov ecx, 4
    call av_streq_ci
    test eax, eax
    jz .Lmi_pass
    # Check GET version mismatch (official Inertia spec)
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "GET"
    call av_streq_cstr
    test eax, eax
    jz .Lmi_run
    cstr rdi, "X-Inertia-Version"
    call av_header
    test rax, rax
    jz .Lmi_run
    mov r12, rax
    mov r13, rdx
    cstr rdi, "INERTIA_VERSION"
    cstr rsi, "1"
    call av_env_or
    mov rdi, r12
    mov rsi, r13
    mov rdx, rax
    call av_streq_cstr
    test eax, eax
    jnz .Lmi_run
    # Version mismatch -> 409 Conflict + X-Inertia-Location: <url>
    mov edi, 409
    call av_status
    call av_out_reset
    call av_path
    mov r12, rax
    mov r13, rdx
    call av_sb_reset
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    call av_query_string
    test rdx, rdx
    jz 1f
    push rax
    push rdx
    mov dil, '?'
    call av_sb_char
    pop rsi
    pop rdi
    call av_sb_mem
1:  call av_sb_finish
    mov rsi, rax
    cstr rdi, "X-Inertia-Location"
    call av_add_header
    jmp .Lmi_done

.Lmi_run:
    call rbx
    # Official Inertia spec: PUT / PATCH / DELETE returning 302 -> 303 See Other
    call av_resp_status_get
    cmp rax, 302
    jne .Lmi_done
    call av_method
    mov r12, rax
    mov r13, rdx
    mov rdi, r12
    mov rsi, r13
    cstr rdx, "PUT"
    call av_streq_cstr
    test eax, eax
    jnz .Lmi_303
    mov rdi, r12
    mov rsi, r13
    cstr rdx, "PATCH"
    call av_streq_cstr
    test eax, eax
    jnz .Lmi_303
    mov rdi, r12
    mov rsi, r13
    cstr rdx, "DELETE"
    call av_streq_cstr
    test eax, eax
    jz .Lmi_done
.Lmi_303:
    mov edi, 303
    call av_status
    jmp .Lmi_done

.Lmi_pass:
    add rsp, 16
    pop r13
    pop r12
    mov rax, rbx
    pop rbx
    jmp rax
.Lmi_done:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

# Build Inertia props JSON, filtering keys if X-Inertia-Partial-Component matches
# component C string rdi and X-Inertia-Partial-Data is present.
# inertia_filter_props(rdi = comp_cstr, rsi = props_p, rdx = props_l) -> (rax, rdx)
inertia_filter_props:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0]=partial_csv_cstr, [8]=props_p, [16]=props_l, [24]=first_flag
    mov rbx, rdi                      # comp_cstr
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    cstr rdi, "X-Inertia-Partial-Component"
    call av_header
    test rax, rax
    jz .Lif_all
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rbx
    call av_streq_cstr
    test eax, eax
    jz .Lif_all
    cstr rdi, "X-Inertia-Partial-Data"
    call av_header
    test rax, rax
    jz .Lif_all
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov [rsp], rax                    # CSV C string (e.g. "user,stats")
    # Build filtered JSON object {"k1":v1,...} from requested keys via av_json_get
    call av_sb_reset
    mov dil, '{'
    call av_sb_char
    mov r12, [rsp]                    # csv cursor
    mov qword ptr [rsp + 24], 0       # count emitted
.Lif_next:
    cmp byte ptr [r12], 0
    je .Lif_end
    mov r13, r12
1:  mov al, [r13]
    test al, al
    jz 2f
    cmp al, ','
    je 2f
    inc r13
    jmp 1b
2:  mov rdi, r12
    mov rsi, r13
    sub rsi, r12
    call av_trim
    mov r14, rax                      # key_p
    mov r15, rdx                      # key_l
    test r15, r15
    jz 3f
    mov rdi, [rsp + 8]
    mov rsi, [rsp + 16]
    mov rdx, r14
    mov rcx, r15
    call av_json_get                  # (rax, rdx) = string/raw value if found
    test rax, rax
    jz 3f
    push rax
    push rdx
    cmp qword ptr [rsp + 24 + 16], 0
    je 21f
    mov dil, ','
    call av_sb_char
21: inc qword ptr [rsp + 24 + 16]
    mov dil, '"'
    call av_sb_char
    mov rdi, r14
    mov rsi, r15
    call av_sb_mem
    cstr rdi, "\":\""
    call av_sb_cstr
    pop rsi                           # val_l
    pop rdi                           # val_p
    call av_sb_mem
    mov dil, '"'
    call av_sb_char
3:  mov r12, r13
    cmp byte ptr [r12], ','
    jne .Lif_next
    inc r12
    jmp .Lif_next
.Lif_end:
    mov dil, '}'
    call av_sb_char
    call av_sb_finish
    jmp .Lif_ret
.Lif_all:
    mov rax, [rsp + 8]
    mov rdx, [rsp + 16]
.Lif_ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Render an Inertia.js response:
# av_inertia_render(rdi = component_cstr, rsi = props_json_p, rdx = props_json_l)
.globl av_inertia_render
av_inertia_render:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0]=url_p, [8]=url_l, [16]=ver_cstr, [24]=page_json_p
    mov rbx, rdi                      # component
    # 1) Filter props if partial reload requested
    call inertia_filter_props
    mov r12, rax                      # props_p
    mov r13, rdx                      # props_l
    # 2) Build full URL (path + optional ?query)
    call av_path
    mov r14, rax
    mov r15, rdx
    call av_sb_reset
    mov rdi, r14
    mov rsi, r15
    call av_sb_mem
    call av_query_string
    test rdx, rdx
    jz 1f
    push rax
    push rdx
    mov dil, '?'
    call av_sb_char
    pop rsi
    pop rdi
    call av_sb_mem
1:  call av_sb_finish
    mov [rsp], rax
    mov [rsp + 8], rdx
    # 3) Resolve INERTIA_VERSION (default "1")
    cstr rdi, "INERTIA_VERSION"
    cstr rsi, "1"
    call av_env_or
    mov [rsp + 16], rax
    # 4) Build Page Object JSON in av_out_buf
    call av_out_reset
    call av_json_begin_obj
    cstr rdi, "component"
    call av_json_key
    mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_json_str
    cstr rdi, "props"
    call av_json_key
    test r12, r12
    jz 2f
    test r13, r13
    jz 2f
    mov rdi, r12
    mov rsi, r13
    call av_out
    jmp 3f
2:  strlit rdi, rsi, "{}"
    call av_out
3:  mov dil, ','
    call av_out_char
    cstr rdi, "\"url\":"
    call av_out_cstr
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_out_json_str
    cstr rdi, ",\"version\":"
    call av_out_cstr
    mov rdi, [rsp + 16]
    call av_strlen
    mov rsi, rax
    mov rdi, [rsp + 16]
    call av_out_json_str
    mov dil, '}'
    call av_out_char

    # Always emit Vary: X-Inertia
    cstr rdi, "Vary"
    strlit rsi, rdx, "X-Inertia"
    call av_add_header

    # 5) Check X-Inertia: true -> return JSON directly, else HTML5 data-page shell!
    cstr rdi, "X-Inertia"
    call av_header
    test rax, rax
    jz .Lir_html
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "true"
    mov ecx, 4
    call av_streq_ci
    test eax, eax
    jz .Lir_html
    call av_json_header
    cstr rdi, "X-Inertia"
    strlit rsi, rdx, "true"
    call av_add_header
    jmp .Lir_done

.Lir_html:
    # Copy Page Object JSON to arena, then emit clean HTML5 shell with HTML-escaped data-page
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call av_dup
    mov r14, rax
    mov r15, rdx
    call av_out_reset
    cstr rdi, "text/html; charset=utf-8"
    call av_content_type
    strlit rdi, rsi, "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>Asmvel</title></head><body><div id=\"app\" data-page=\""
    call av_out
    mov rdi, r14
    mov rsi, r15
    call av_out_html
    strlit rdi, rsi, "\"></div></body></html>"
    call av_out

.Lir_done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
