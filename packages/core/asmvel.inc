# ============================================================================
#  Asmvel - a Laravel-shaped web framework in x86-64 assembly (GAS, Intel)
#  Include this file from every framework and app source file.
# ============================================================================
.intel_syntax noprefix
.pushsection .note.GNU-stack,"",@progbits
.popsection

# ---------------------------------------------------------------- syscalls --
.equ SYS_read,          0
.equ SYS_write,         1
.equ SYS_open,          2
.equ SYS_close,         3
.equ SYS_stat,          4
.equ SYS_fstat,         5
.equ SYS_poll,          7
.equ SYS_lseek,         8
.equ SYS_mmap,          9
.equ SYS_munmap,        11
.equ SYS_rt_sigaction,  13
.equ SYS_writev,        20
.equ SYS_access,        21
.equ SYS_nanosleep,     35
.equ SYS_getpid,        39
.equ SYS_sendfile,      40
.equ SYS_socket,        41
.equ SYS_connect,       42
.equ SYS_accept,        43
.equ SYS_sendto,        44
.equ SYS_recvfrom,      45
.equ SYS_shutdown,      48
.equ SYS_bind,          49
.equ SYS_listen,        50
.equ SYS_setsockopt,    54
.equ SYS_fork,          57
.equ SYS_exit,          60
.equ SYS_wait4,         61
.equ SYS_kill,          62
.equ SYS_fcntl,         72
.equ SYS_rename,        82
.equ SYS_mkdir,         83
.equ SYS_unlink,        87
.equ SYS_symlink,       88
.equ SYS_getdents64,    217
.equ SYS_clock_gettime, 228
.equ SYS_exit_group,    231
.equ SYS_epoll_wait,    232
.equ SYS_epoll_ctl,     233
.equ SYS_accept4,       288
.equ SYS_epoll_create1, 291
.equ SYS_getrandom,     318

.equ O_RDONLY,    0
.equ O_WRONLY,    1
.equ O_CREAT,     0x40
.equ O_TRUNC,     0x200
.equ O_APPEND,    0x400
.equ O_DIRECTORY, 0x10000

.equ SQLITE_ROW,  100
.equ SQLITE_DONE, 101

# Route table entry layout (section asmvel_routes)
.equ ROUTE_METHOD,  0
.equ ROUTE_PATH,    8
.equ ROUTE_HANDLER, 16
.equ ROUTE_MW,      24
.equ ROUTE_NAME,    32
.equ ROUTE_ACTION,  40
.equ ROUTE_SIZE,    48

# Uploaded file (multipart part) layout, see av_file
.equ PART_NAME,     0
.equ PART_FILENAME, 16
.equ PART_CTYPE,    32
.equ PART_DATA,     48
.equ PART_SIZE,     64

# ------------------------------------------------------------ small helpers --

# cstr reg, "text"   -> reg = pointer to a NUL-terminated literal (merged/deduped by ld)
.macro cstr reg, text
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lcs\@: .asciz "\text"
    .popsection
    lea \reg, [rip + .Lcs\@]
.endm

# strlit preg, lreg, "text"  -> preg = ptr, lreg = length (no NUL needed)
.macro strlit preg, lreg, text
    .pushsection .rodata
    .Lsl\@: .ascii "\text"
    .Lsle\@:
    .popsection
    lea \preg, [rip + .Lsl\@]
    mov \lreg, .Lsle\@ - .Lsl\@
.endm

# Define an exported function (individually GC-able via --gc-sections)
.macro action name
    .section .text.\name,"ax",@progbits
    .globl \name
    .type \name, @function
    \name:
.endm
.macro controller name
    action \name
.endm
.macro middleware name
    action \name
.endm

# ------------------------------------------------------------------ routing --
# Nested route_group support (up to 6 levels deep). Each level accumulates
# its path prefix and middleware list onto the outer groups.
.set _av_grp_depth, 0
.macro _av_gp1
.endm
.macro _av_gp2
.endm
.macro _av_gp3
.endm
.macro _av_gp4
.endm
.macro _av_gp5
.endm
.macro _av_gp6
.endm
.macro _av_gm1
.endm
.macro _av_gm2
.endm
.macro _av_gm3
.endm
.macro _av_gm4
.endm
.macro _av_gm5
.endm
.macro _av_gm6
.endm

.macro current_prefix
    .if _av_grp_depth >= 1
        _av_gp1
    .endif
    .if _av_grp_depth >= 2
        _av_gp2
    .endif
    .if _av_grp_depth >= 3
        _av_gp3
    .endif
    .if _av_grp_depth >= 4
        _av_gp4
    .endif
    .if _av_grp_depth >= 5
        _av_gp5
    .endif
    .if _av_grp_depth >= 6
        _av_gp6
    .endif
.endm

.macro current_group_mw
    .if _av_grp_depth >= 1
        _av_gm1
    .endif
    .if _av_grp_depth >= 2
        _av_gm2
    .endif
    .if _av_grp_depth >= 3
        _av_gm3
    .endif
    .if _av_grp_depth >= 4
        _av_gm4
    .endif
    .if _av_grp_depth >= 5
        _av_gm5
    .endif
    .if _av_grp_depth >= 6
        _av_gm6
    .endif
.endm

# route_group "/prefix", mw1, mw2 ...     ...routes...     end_group
.macro route_group prefix, mw:vararg
    .set _av_grp_depth, _av_grp_depth + 1
    .if _av_grp_depth == 1
        .purgem _av_gp1
        .macro _av_gp1
            .ascii "\prefix"
        .endm
        .purgem _av_gm1
        .macro _av_gm1
            .irp m, \mw
                .ifnb \m
                    .quad \m
                .endif
            .endr
        .endm
    .elseif _av_grp_depth == 2
        .purgem _av_gp2
        .macro _av_gp2
            .ascii "\prefix"
        .endm
        .purgem _av_gm2
        .macro _av_gm2
            .irp m, \mw
                .ifnb \m
                    .quad \m
                .endif
            .endr
        .endm
    .elseif _av_grp_depth == 3
        .purgem _av_gp3
        .macro _av_gp3
            .ascii "\prefix"
        .endm
        .purgem _av_gm3
        .macro _av_gm3
            .irp m, \mw
                .ifnb \m
                    .quad \m
                .endif
            .endr
        .endm
    .elseif _av_grp_depth == 4
        .purgem _av_gp4
        .macro _av_gp4
            .ascii "\prefix"
        .endm
        .purgem _av_gm4
        .macro _av_gm4
            .irp m, \mw
                .ifnb \m
                    .quad \m
                .endif
            .endr
        .endm
    .elseif _av_grp_depth == 5
        .purgem _av_gp5
        .macro _av_gp5
            .ascii "\prefix"
        .endm
        .purgem _av_gm5
        .macro _av_gm5
            .irp m, \mw
                .ifnb \m
                    .quad \m
                .endif
            .endr
        .endm
    .elseif _av_grp_depth == 6
        .purgem _av_gp6
        .macro _av_gp6
            .ascii "\prefix"
        .endm
        .purgem _av_gm6
        .macro _av_gm6
            .irp m, \mw
                .ifnb \m
                    .quad \m
                .endif
            .endr
        .endm
    .else
        .error "route_group nested deeper than 6 levels"
    .endif
.endm

.macro end_group
    .if _av_grp_depth > 0
        .set _av_grp_depth, _av_grp_depth - 1
    .endif
.endm

# route GET, "/users/{id}", UserController_show, "users.show", mw1, mw2 ...
.macro route method, path, handler, name, mw:vararg
    .pushsection .rodata
    .Lrm\@: .asciz "\method"
    .Lrp\@: current_prefix
            .asciz "\path"
    .Lrn\@: .asciz "\name"
    .Lra\@: .asciz "\handler"
    .balign 8
    .Lrw\@: current_group_mw
    .irp m, \mw
        .ifnb \m
            .quad \m
        .endif
    .endr
    .quad 0
    .popsection
    .pushsection asmvel_routes, "awR", @progbits
    .balign 8
    .quad .Lrm\@, .Lrp\@, \handler, .Lrw\@, .Lrn\@, .Lra\@
    .popsection
.endm

# api_resource "/posts", PostController, "posts", mw...
#   -> GET index, POST store, GET show, PUT/PATCH update, DELETE destroy
.macro api_resource path, ctrl, name, mw:vararg
    route GET,    "\path",      \ctrl\()_index,   "\name\().index",   \mw
    route POST,   "\path",      \ctrl\()_store,   "\name\().store",   \mw
    route GET,    "\path/{id}", \ctrl\()_show,    "\name\().show",    \mw
    route PUT,    "\path/{id}", \ctrl\()_update,  "\name\().update",  \mw
    route PATCH,  "\path/{id}", \ctrl\()_update,  "",                 \mw
    route DELETE, "\path/{id}", \ctrl\()_destroy, "\name\().destroy", \mw
.endm

# Global (every request) middleware, in declaration order
.macro global_middleware mw
    .pushsection asmvel_global_mw, "awR", @progbits
    .balign 8
    .quad \mw
    .popsection
.endm

# ------------------------------------------------------------- jobs & cron --
# job "SendWelcomeEmail", SendWelcomeEmail     handler(rdi=payload, rsi=len)
.macro job name, handler
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Ljn\@: .asciz "\name"
    .popsection
    .pushsection asmvel_jobs, "awR", @progbits
    .balign 8
    .quad .Ljn\@, \handler
    .popsection
.endm

# schedule 60, PruneSessions, "prune-sessions"   (every N seconds)
.macro schedule seconds, handler, name
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lsn\@: .asciz "\name"
    .popsection
    .pushsection asmvel_schedule, "awR", @progbits
    .balign 8
    .quad \seconds, \handler, .Lsn\@
    .popsection
.endm

# ------------------------------------------------------------------ models --
# model Post, "posts", fillable="title,body", hidden="password",
#       timestamps=1, soft_deletes=1, owner="user_id", per_page=15,
#       rules="title:required|string|max:255", sortable="title,created_at"
#   timestamps: created_at / updated_at are set on create and update
#   soft_deletes: delete sets deleted_at; queries skip trashed rows
#   owner: column filled with the user id on create; update / delete by
#          anyone else is 403 (a built-in policy)
#   rules: validation for store (and, with "sometimes", for update)
.macro model name, table, fillable="", hidden="", timestamps=1, soft_deletes=0, owner="", per_page=15, rules="", sortable=""
    .pushsection .rodata
    .Lmt\@: .asciz "\table"
    .Lmf\@: .asciz "\fillable"
    .Lmh\@: .asciz "\hidden"
    .Lmo\@: .asciz "\owner"
    .Lmr\@: .asciz "\rules"
    .Lms\@: .asciz "\sortable"
    .Lmc\@: .ascii "App"
             .byte 92
             .ascii "Models"
             .byte 92
             .asciz "\name"
    .balign 8
    .globl \name
    \name: .quad .Lmt\@, .Lmf\@, .Lmh\@, (\timestamps) | ((\soft_deletes) << 1)
            .quad .Lmo\@, \per_page, .Lmr\@, .Lms\@, .Lmc\@
    .popsection
.endm

# belongs_to Post, "author", User, "user_id"   ->  post.author = users[user_id]
# has_many   User, "posts",  Post, "user_id"   ->  user.posts  = posts where user_id
# Loaded with av_q_with(b, "author") or ?include=author on resource routes.
.macro belongs_to model, rel, target, fk
    .pushsection .rodata
    .Lbn\@: .asciz "\rel"
    .Lbf\@: .asciz "\fk"
    .popsection
    .pushsection asmvel_relations, "aR", @progbits
    .balign 8
    .quad \model, .Lbn\@, \target, .Lbf\@, 0
    .popsection
.endm
.macro has_many model, rel, target, fk
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lhn\@: .asciz "\rel"
    .Lhf\@: .asciz "\fk"
    .popsection
    .pushsection asmvel_relations, "aR", @progbits
    .balign 8
    .quad \model, .Lhn\@, \target, .Lhf\@, 1
    .popsection
.endm

# model_controller PostController, Post -> generates the 5 resource actions
.macro model_controller ctrl, mdl
    action \ctrl\()_index
        lea rdi, [rip + \mdl]
        jmp av_model_index
    action \ctrl\()_show
        lea rdi, [rip + \mdl]
        jmp av_model_show
    action \ctrl\()_store
        lea rdi, [rip + \mdl]
        jmp av_model_store
    action \ctrl\()_update
        lea rdi, [rip + \mdl]
        jmp av_model_update
    action \ctrl\()_destroy
        lea rdi, [rip + \mdl]
        jmp av_model_destroy
.endm

# ---------------------------------------------------- controller sugar ------
# These expand to calls; they clobber caller-saved registers.

.macro view name
    cstr rdi, "\name"
    call av_view
.endm

.macro view_with key, reg_ptr, reg_len
    mov rsi, \reg_ptr
    mov rdx, \reg_len
    cstr rdi, "\key"
    call av_view_with
.endm

# view_collection "posts", "SELECT * FROM posts"   (no bound parameters)
.macro view_collection name, sql
    xor edx, edx
    xor ecx, ecx
    cstr rdi, "\name"
    cstr rsi, "\sql"
    call av_view_collection
.endm

# view_collection_bind "notes", "SELECT ... WHERE user_id = ?", ptr, len
.macro view_collection_bind name, sql, reg_ptr, reg_len
    mov rdx, \reg_ptr
    mov rcx, \reg_len
    cstr rdi, "\name"
    cstr rsi, "\sql"
    call av_view_collection
.endm

.macro json_literal text
    call av_json_header
    strlit rdi, rsi, "\text"
    call av_out
.endm

.macro redirect_to path
    cstr rdi, "\path"
    call av_redirect
.endm

# input "email"   -> rax = ptr, rdx = len (0,0 when missing)
.macro input key
    cstr rdi, "\key"
    call av_input
.endm

.macro param key
    cstr rdi, "\key"
    call av_param
.endm

.macro flash key, text                # session()->flash(key, __(text))
    strlit rdi, rsi, "\text"
    call av_trans
    mov rsi, rax
    cstr rdi, "\key"
    call av_flash
.endm

.macro dispatch_job name
    cstr rdi, "\name"
    call av_dispatch
.endm

.macro log_info text
    strlit rsi, rdx, "\text"
    cstr rdi, "info"
    call av_log
.endm

# on_request_reset fn  -> fn is called before every request on a connection
.macro on_request_reset fn
    .pushsection asmvel_reset, "awR", @progbits
    .balign 8
    .quad \fn
    .popsection
.endm

# command "name", handler, "description"  -> console command (exit code in eax)
# Handlers read arguments with av_arg(i) (i = 2 is the first after the name),
# av_option("--flag") (value after '=' or empty) and av_has_flag.
.macro command name, handler, desc=""
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lcmdn\@: .asciz "\name"
    .Lcmdd\@: .asciz "\desc"
    .popsection
    .pushsection asmvel_commands, "awR", @progbits
    .balign 8
    .quad .Lcmdn\@, \handler, .Lcmdd\@
    .popsection
.endm

# throttle Name, max, decay_seconds  -> rate-limiting middleware `Name`
# (per user id, else per client IP; like Laravel's throttle:max,minutes)
.macro throttle name, max, decay
    .text
    .globl \name
\name:
    mov esi, \max
    mov edx, \decay
    cstr rcx, "\name"
    jmp av_throttle
.endm

# validation_rule "name", fn  -> custom validation rule. fn gets the rule's
# parameter in (rdi,rsi), reads the value with av_validation_value and reports
# a failure with av_validation_fail_msg("The :attribute field ...").
.macro validation_rule name, fn
    .pushsection .rodata
    .Lvr\@: .asciz "\name"
    .popsection
    .pushsection asmvel_vrules, "awR", @progbits
    .balign 8
    .quad .Lvr\@, \fn
    .popsection
.endm

# validate "field:rule|rule;field:rule", failed_label
#   -> on failure the 422 / redirect-back response is ready; jumps to the label
.macro validate rules, failed
    cstr rdi, "\rules"
    call av_validate
    test eax, eax
    jz \failed
.endm

# ------------------------------------------------------------ authorization --
# gate "update-note", NotePolicy_update
#   fn(rdi,rsi = user id, rdx,rcx = argument (0,0 if none)) -> eax 1 = allow
.macro gate name, fn
    .pushsection .rodata
    .Lgaten\@: .asciz "\name"
    .popsection
    .pushsection asmvel_gates, "awR", @progbits
    .balign 8
    .quad .Lgaten\@, \fn
    .popsection
.endm

# authorize "update-note", arg_ptr_reg, arg_len_reg, denied_label
# Like $this->authorize(): on denial the 403 response is already made.
.macro authorize name, argp, argl, denied
    mov rdx, \argp
    mov rcx, \argl
    strlit rdi, rsi, "\name"
    call av_authorize
    test eax, eax
    jz \denied
.endm

# redirect_route "dashboard"  (no parameters)
.macro redirect_route name
    strlit rdi, rsi, "\name"
    xor edx, edx
    xor ecx, ecx
    call av_route_url
    mov rdi, rax
    mov rsi, rdx
    call av_redirect_n
.endm

# ------------------------------------------------------------------ events --
# listen "Registered", Handler            sync listener: Handler(rdi = payload p, rsi = l)
# listen_queued "Registered", "JobName"   queued listener (ShouldQueue): pushes the job
.macro listen event, fn
    .pushsection .rodata
    .Lle\@: .asciz "\event"
    .Lln\@: .asciz "\fn"
    .popsection
    .pushsection asmvel_listeners, "aR", @progbits
    .balign 8
    .quad .Lle\@, \fn, 0, .Lln\@
    .popsection
.endm
.macro listen_queued event, job
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lqe\@: .asciz "\event"
    .Lqj\@: .asciz "\job"
    .popsection
    .pushsection asmvel_listeners, "aR", @progbits
    .balign 8
    .quad .Lqe\@, 0, .Lqj\@, .Lqj\@
    .popsection
.endm
# event "Registered", reg_p, reg_l   -> av_event (clobbers caller-saved registers)
.macro event name, reg_p, reg_l
    mov rsi, \reg_p
    mov rdx, \reg_l
    cstr rdi, "\name"
    call av_event
.endm

# ---------------------------------------------- ahead-of-time compiled views --
# compiled_view "auth.login", av_cv_auth_login
.macro compiled_view name, fn
    .pushsection .rodata
    .Lcvn\@: .asciz "\name"
    .popsection
    .pushsection asmvel_compiled_views, "awR", @progbits
    .balign 8
    .quad .Lcvn\@, \fn
    .popsection
.endm

# ================================================== ergonomic assembly helpers
# Auto-aligned ABI-safe function frames (no manual rsp alignment math needed).
# Inside fn_begin..end_fn:
#   - rbx, r12, r13, r14, r15 are safely saved and free for your local state
#   - [rsp + 0 .. locals-1] is 16-byte aligned scratch / bind-array space
#   - `fn_return` exits early with clean stack teardown
.set _av_fn_frame, 8

.macro fn_begin name, locals=0
    action \name
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    .set _av_fn_frame, (((\locals) + 15) & -16) + 8
    sub rsp, _av_fn_frame
.endm

.macro controller_fn name, locals=0
    fn_begin \name, \locals
.endm

.macro action_fn name, locals=0
    fn_begin \name, \locals
.endm

# middleware_fn Name, locals=0 -> saves $next in rbx automatically; call `call_next`
.macro middleware_fn name, locals=0
    fn_begin \name, \locals
    mov rbx, rdi
.endm

.macro call_next
    call rbx
.endm

.macro fn_return
    add rsp, _av_fn_frame
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.endm

.macro end_fn
    fn_return
.endm

# ---- Eloquent query builder sugar (chainable via rax or a saved reg) --------
.macro query mdl
    lea rdi, [rip + \mdl]
    call av_model_query
.endm

.macro q_with breg, rels
    mov rdi, \breg
    cstr rsi, "\rels"
    call av_q_with
.endm

.macro q_where_eq breg, col, preg, lreg
    mov rdi, \breg
    mov rdx, \preg
    mov rcx, \lreg
    cstr rsi, "\col"
    call av_q_where_eq
.endm

.macro q_where breg, col, op, preg, lreg
    mov rdi, \breg
    mov rcx, \preg
    mov r8, \lreg
    cstr rsi, "\col"
    cstr rdx, "\op"
    call av_q_where
.endm

.macro q_order_by breg, col, desc=0
    mov rdi, \breg
    cstr rsi, "\col"
    mov edx, \desc
    call av_q_order_by
.endm

.macro q_latest breg
    mov rdi, \breg
    call av_q_latest
.endm

.macro q_limit breg, n
    mov rdi, \breg
    mov rsi, \n
    call av_q_limit
.endm

.macro q_offset breg, n
    mov rdi, \breg
    mov rsi, \n
    call av_q_offset
.endm

.macro q_with_trashed breg
    mov rdi, \breg
    call av_q_with_trashed
.endm

.macro q_count breg
    mov rdi, \breg
    call av_q_count
.endm

.macro q_get_json breg
    mov rdi, \breg
    call av_q_get_json
.endm

.macro q_first_json breg
    mov rdi, \breg
    call av_q_first_json
.endm

.macro q_paginate_json breg, per_page=0
    mov rdi, \breg
    mov esi, \per_page
    call av_q_paginate_json
.endm

.macro q_view_paginate name, breg, per_page=0
    mov rsi, \breg
    cstr rdi, "\name"
    mov edx, \per_page
    call av_view_paginate
.endm

# ---- HTTP response & control-flow sugar -------------------------------------
.macro respond_json
    call av_json_header
.endm

.macro respond_status code
    mov edi, \code
    call av_status
.endm

.macro respond_header name, value
    strlit rsi, rdx, "\value"
    cstr rdi, "\name"
    call av_add_header
.endm

.macro respond_text text
    strlit rdi, rsi, "\text"
    call av_out
.endm

.macro abort_code code
    mov edi, \code
    call av_abort
.endm

.macro abort_if_zero reg, code
    test \reg, \reg
    jnz .Laiz\@
    mov edi, \code
    call av_abort
    fn_return
.Laiz\@:
.endm

.macro view_var key, text
    strlit rsi, rdx, "\text"
    cstr rdi, "\key"
    call av_view_with
.endm

# ---- DB bind & query sugar --------------------------------------------------
# bind_slot base_reg, idx, ptr_reg, len_reg
.macro bind_slot base, idx, preg, lreg
    mov [\base + (\idx) * 16], \preg
    mov [\base + (\idx) * 16 + 8], \lreg
.endm

.macro db_exec sql
    cstr rdi, "\sql"
    call av_db_exec
.endm

.macro db_run sql, binds_reg, count
    mov rsi, \binds_reg
    mov edx, \count
    cstr rdi, "\sql"
    call av_db_run
.endm

.macro db_value sql, binds_reg, count
    mov rsi, \binds_reg
    mov edx, \count
    cstr rdi, "\sql"
    call av_db_value
.endm

.macro if_streq preg, lreg, lit, target
    mov rdi, \preg
    mov rsi, \lreg
    cstr rdx, "\lit"
    call av_streq_cstr
    test eax, eax
    jnz \target
.endm

.macro if_strne preg, lreg, lit, target
    mov rdi, \preg
    mov rsi, \lreg
    cstr rdx, "\lit"
    call av_streq_cstr
    test eax, eax
    jz \target
.endm

# ---- RPC / gRPC registration macros (packages/rpc) --------------------------
# rpc_method "chirps.get", rpc_chirps_get
#   handler(rdi = params_ptr, rsi = params_len) -> writes JSON result via av_json_*
.macro rpc_method name, fn
    .pushsection .rodata
    .Lrpcn\@: .asciz "\name"
    .popsection
    .pushsection asmvel_rpc_methods, "awR", @progbits
    .balign 8
    .quad .Lrpcn\@, \fn
    .popsection
.endm

# grpc_method "/chirper.ChirpService/GetChirp", grpc_get_chirp
#   handler(rdi = req_pb, rsi = req_len, rdx = resp_buf, rcx = resp_cap) -> rax = resp_len (or <0 = -grpc_status)
.macro grpc_method full_path, fn
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lgrpcn\@: .asciz "\full_path"
    .popsection
    .pushsection asmvel_grpc_methods, "awR", @progbits
    .balign 8
    .quad .Lgrpcn\@, \fn
    .popsection
.endm

# ---- High-Level Modern HTTP, JSON, Upload, Caching & SSE DSL ----------------
# Eliminates manual register plumbing for common JSON/body/header/spec operations.

.macro json_obj
    call av_json_begin_obj
.endm

.macro json_end
    call av_json_end_obj
.endm

.macro json_arr
    call av_json_begin_arr
.endm

.macro json_arr_end
    call av_json_end_arr
.endm

# json_field_lit "status", "ok"
.macro json_field_lit key, val
    cstr rdi, "\key"
    call av_json_key
    strlit rdi, rsi, "\val"
    call av_json_str
.endm

# json_field_str "name", ptr_reg, len_reg
.macro json_field_str key, preg, lreg
    push \lreg
    push \preg
    cstr rdi, "\key"
    call av_json_key
    pop rdi
    pop rsi
    call av_json_str
.endm

# json_field_int "count", val_reg
.macro json_field_int key, vreg
    push \vreg
    sub rsp, 8
    cstr rdi, "\key"
    call av_json_key
    add rsp, 8
    pop rdi
    call av_json_int
.endm

# json_field_bool "active", 1
.macro json_field_bool key, val
    cstr rdi, "\key"
    call av_json_key
    mov edi, \val
    call av_json_bool
.endm

# Request body & header helpers (supports JSON, form-urlencoded, multipart, raw)
.macro json_input key
    cstr rdi, "\key"
    call av_input
.endm

.macro file_upload field
    cstr rdi, "\field"
    call av_file
.endm

.macro file_count field=""
    .ifb \field
        xor edi, edi
    .else
        cstr rdi, "\field"
    .endif
    call av_file_count
.endm

.macro file_at field, idx_reg
    mov rsi, \idx_reg
    cstr rdi, "\field"
    call av_file_at
.endm

.macro raw_body
    call av_body
.endm

.macro req_header name
    cstr rdi, "\name"
    call av_header
.endm

# RFC 9457 / JSON / HTML abort with custom message
.macro problem_abort code, message
    mov edi, \code
    cstr rsi, "\message"
    call av_abort_msg
.endm

# RFC 8297 103 Early Hints (e.g., early_hints "</css/app.css>; rel=preload; as=style")
.macro early_hints link_header
    cstr rdi, "\link_header"
    call av_early_hints
.endm

# RFC 9111 Cache-Control helper
.macro cache_control value
    respond_header "Cache-Control", "\value"
.endm

# WHATWG Server-Sent Events (text/event-stream) helpers
.macro sse_begin
    cstr rdi, "text/event-stream; charset=utf-8"
    call av_content_type
    respond_header "Cache-Control", "no-cache"
.endm

.macro sse_event name, data_text
    strlit rdi, rsi, "event: \name\ndata: \data_text\n\n"
    call av_out
.endm

# Multi-disk Storage DSL (FILESYSTEM_DISK=public|local|s3|memory, FILESYSTEM_ROOT)
.macro storage_write path_p, path_l, data_p, data_l
    mov rdi, \path_p
    mov rsi, \path_l
    mov rdx, \data_p
    mov rcx, \data_l
    call av_storage_write
.endm

.macro storage_get path_p, path_l
    mov rdi, \path_p
    mov rsi, \path_l
    call av_storage_get
.endm

.macro storage_exists path_p, path_l
    mov rdi, \path_p
    mov rsi, \path_l
    call av_storage_exists
.endm

.macro storage_delete path_p, path_l
    mov rdi, \path_p
    mov rsi, \path_l
    call av_storage_delete
.endm

.macro storage_register_disk name, driver, root_or_bucket
    cstr rdi, "\name"
    cstr rsi, "\driver"
    cstr rdx, "\root_or_bucket"
    call av_storage_register_disk
.endm

.macro storage_use_disk name
    cstr rdi, "\name"
    call av_storage_use_disk
.endm

# Inertia.js v1/v2 Protocol DSL
# inertia "Dashboard", props_ptr_reg, props_len_reg
.macro inertia component, props_p, props_l
    mov rsi, \props_p
    mov rdx, \props_l
    cstr rdi, "\component"
    call av_inertia_render
.endm

# inertia_lit "Dashboard", "{\"user\":\"Alice\"}"
.macro inertia_lit component, props_json
    strlit rsi, rdx, "\props_json"
    cstr rdi, "\component"
    call av_inertia_render
.endm

# Pure-Assembly Testing Framework DSL (packages/testing)
# Register a test case in retained ELF section `asmvel_tests`
.macro test_case suite, name, fn_label
    .pushsection .rodata
    .Lts_\@: .asciz "\suite"
    .Ltn_\@: .asciz "\name"
    .popsection
    .pushsection asmvel_tests,"aR",@progbits
    .balign 8
    .quad .Lts_\@, .Ltn_\@, \fn_label
    .popsection
.endm

# ABI-safe test function wrapper
.macro test_fn name
    action_fn \name
.endm

.macro assert_eq actual, expected, msg="assert_eq failed"
    mov rdi, \actual
    mov rsi, \expected
    cstr rdx, "\msg"
    call av_assert_eq
.endm

.macro assert_ne actual, not_expected, msg="assert_ne failed"
    mov rdi, \actual
    mov rsi, \not_expected
    cstr rdx, "\msg"
    call av_assert_ne
.endm

.macro assert_true cond, msg="assert_true failed"
    mov rdi, \cond
    cstr rsi, "\msg"
    call av_assert_true
.endm

.macro assert_str_eq ptr, len, expected, msg="assert_str_eq failed"
    mov rdi, \ptr
    mov rsi, \len
    strlit rdx, rcx, "\expected"
    cstr r8, "\msg"
    call av_assert_str_eq
.endm

.macro assert_contains ptr, len, needle, msg="assert_contains failed"
    mov rdi, \ptr
    mov rsi, \len
    strlit rdx, rcx, "\needle"
    cstr r8, "\msg"
    call av_assert_contains
.endm

.macro test_header name, val
    strlit rdi, rsi, "\name"
    strlit rdx, rcx, "\val"
    call av_test_with_header
.endm

.macro test_get path
    strlit rdi, rsi, "GET"
    strlit rdx, rcx, "\path"
    xor r8d, r8d
    xor r9d, r9d
    call av_test_http
.endm

.macro test_get_json path
    strlit rdi, rsi, "GET"
    strlit rdx, rcx, "\path"
    xor r8d, r8d
    xor r9d, r9d
    call av_test_http_json
.endm

.macro test_post_json path, body
    strlit rdi, rsi, "POST"
    strlit rdx, rcx, "\path"
    strlit r8, r9, "\body"
    call av_test_http_json
.endm

.macro test_put_json path, body
    strlit rdi, rsi, "PUT"
    strlit rdx, rcx, "\path"
    strlit r8, r9, "\body"
    call av_test_http_json
.endm

.macro test_patch_json path, body
    strlit rdi, rsi, "PATCH"
    strlit rdx, rcx, "\path"
    strlit r8, r9, "\body"
    call av_test_http_json
.endm

.macro test_delete_json path
    strlit rdi, rsi, "DELETE"
    strlit rdx, rcx, "\path"
    xor r8d, r8d
    xor r9d, r9d
    call av_test_http_json
.endm

.macro test_req method, path, body=""
    strlit rdi, rsi, "\method"
    strlit rdx, rcx, "\path"
    strlit r8, r9, "\body"
    call av_test_http
.endm

.macro assert_status code
    mov edi, \code
    call av_assert_status
.endm

.macro assert_body_contains needle
    strlit rdi, rsi, "\needle"
    call av_assert_body_contains
.endm

.macro assert_json_has key
    strlit rdi, rsi, "\"\key\":"
    call av_assert_body_contains
.endm

.macro assert_header_contains needle
    strlit rdi, rsi, "\needle"
    call av_assert_header_contains
.endm

.macro assert_ctype needle
    strlit rdi, rsi, "\needle"
    call av_assert_ctype_contains
.endm

# ---- Optional Native Multi-DB Power Macros (SQLite / MySQL 8.4 / Postgres) --
.macro db_savepoint name
    cstr rdi, "\name"
    call av_db_savepoint
.endm

.macro db_rollback_to name
    cstr rdi, "\name"
    call av_db_rollback_to
.endm

.macro db_release name
    cstr rdi, "\name"
    call av_db_release_savepoint
.endm

.macro db_raw_json sql
    cstr rdi, "\sql"
    call av_db_raw_json
.endm

# ---- Optional Native SurrealDB v2 SDK Macros (packages/surreal) -------------
.macro surreal_connect url
    cstr rdi, "\url"
    call av_surreal_connect
.endm

.macro surreal_use ns, db
    cstr rdi, "\ns"
    cstr rsi, "\db"
    call av_surreal_use
.endm

.macro surreal_query sql
    cstr rdi, "\sql"
    call av_surreal_query
.endm

.macro surreal_select thing
    cstr rdi, "\thing"
    call av_surreal_select
.endm

.macro surreal_create thing, json
    cstr rdi, "\thing"
    cstr rsi, "\json"
    call av_surreal_create
.endm

.macro surreal_insert table, json
    cstr rdi, "\table"
    cstr rsi, "\json"
    call av_surreal_insert
.endm

.macro surreal_update thing, json
    cstr rdi, "\thing"
    cstr rsi, "\json"
    call av_surreal_update
.endm

.macro surreal_merge thing, json
    cstr rdi, "\thing"
    cstr rsi, "\json"
    call av_surreal_merge
.endm

.macro surreal_patch thing, patch_json
    cstr rdi, "\thing"
    cstr rsi, "\patch_json"
    call av_surreal_patch
.endm

.macro surreal_upsert thing, json
    cstr rdi, "\thing"
    cstr rsi, "\json"
    call av_surreal_upsert
.endm

.macro surreal_delete thing
    cstr rdi, "\thing"
    call av_surreal_delete
.endm

.macro surreal_relate in_id, edge, out_id, json=""
    cstr rdi, "\in_id"
    cstr rsi, "\edge"
    cstr rdx, "\out_id"
    cstr rcx, "\json"
    call av_surreal_relate
.endm

.macro surreal_traverse start_id, path_expr
    cstr rdi, "\start_id"
    cstr rsi, "\path_expr"
    call av_surreal_traverse
.endm

.macro surreal_vector_search table, col, vec_json, k, metric="cosine"
    cstr rdi, "\table"
    cstr rsi, "\col"
    cstr rdx, "\vec_json"
    mov ecx, \k
    cstr r8, "\metric"
    call av_surreal_vector_search
.endm

.macro surreal_fts table, col, term
    cstr rdi, "\table"
    cstr rsi, "\col"
    cstr rdx, "\term"
    call av_surreal_fts
.endm

.macro surreal_live table
    cstr rdi, "\table"
    call av_surreal_live
.endm

.macro surreal_kill uuid_reg
    mov rdi, \uuid_reg
    call av_surreal_kill
.endm

# Multi-Tenant / Dynamic Multi-Connection Database & SurrealDB DSL (zero .env lock-in!)
.macro db_register name, driver, dsn
    cstr rdi, "\name"
    cstr rsi, "\driver"
    cstr rdx, "\dsn"
    call av_db_register
.endm

.macro db_use name
    cstr rdi, "\name"
    call av_db_use
.endm

.macro db_use_dynamic drv_reg, dsn_reg
    mov rdi, \drv_reg
    mov rsi, \dsn_reg
    call av_db_use_dsn
.endm

.macro surreal_register name, url, ns, db, token=""
    cstr rdi, "\name"
    cstr rsi, "\url"
    cstr rdx, "\ns"
    cstr rcx, "\db"
    cstr r8, "\token"
    call av_surreal_register
.endm

.macro surreal_use_conn name
    cstr rdi, "\name"
    call av_surreal_use_conn
.endm

# SurrealDB v3 & v4 Protocol, CBOR v2, GraphQL, DEFINE API & Client Transactions
.macro surreal_protocol ver
    mov edi, \ver
    call av_surreal_set_protocol
.endm

.macro surreal_ready
    call av_surreal_ready
.endm

.macro surreal_graphql query, vars=""
    cstr rdi, "\query"
    cstr rsi, "\vars"
    call av_surreal_graphql
.endm

.macro surreal_api method, endpoint, body=""
    cstr rdi, "\method"
    cstr rsi, "\endpoint"
    cstr rdx, "\body"
    call av_surreal_api_call
.endm

.macro surreal_begin
    call av_surreal_begin
.endm

.macro surreal_commit txn_reg
    mov rdi, \txn_reg
    call av_surreal_commit
.endm

.macro surreal_cancel txn_reg
    mov rdi, \txn_reg
    call av_surreal_cancel
.endm

# OpenTelemetry (OTel v1.3) & Auto GPU/CPU DSL Macros (packages/telemetry, packages/gpu)
.macro otel_span_begin name
    cstr rdi, "\name"
    call av_otel_span_begin
.endm

.macro otel_span_end
    call av_otel_span_end
.endm

.macro otel_counter_inc delta=1
    mov edi, \delta
    call av_otel_counter_inc
.endm

.macro otel_log severity, message
    cstr rdi, "\severity"
    cstr rsi, "\message"
    call av_otel_build_otlp_logs_json
    cstr rdi, "/v1/logs"
    mov rsi, rax
    call av_otel_export_otlp
.endm

.macro gpu_auto_vec_add dst, a, b, count
    mov rdi, \dst
    mov rsi, \a
    mov rdx, \b
    mov rcx, \count
    call av_gpu_auto_vec_add_f32
.endm


