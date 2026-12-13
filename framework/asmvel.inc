# ============================================================================
#  Asmvel - a Laravel-shaped web framework in x86-64 assembly (GAS, Intel)
#  Include this file from every framework and app source file.
# ============================================================================
.intel_syntax noprefix

# ---------------------------------------------------------------- syscalls --
.equ SYS_read,          0
.equ SYS_write,         1
.equ SYS_open,          2
.equ SYS_close,         3
.equ SYS_fstat,         5
.equ SYS_rt_sigaction,  13
.equ SYS_nanosleep,     35
.equ SYS_getpid,        39
.equ SYS_socket,        41
.equ SYS_accept,        43
.equ SYS_bind,          49
.equ SYS_listen,        50
.equ SYS_setsockopt,    54
.equ SYS_fork,          57
.equ SYS_exit,          60
.equ SYS_wait4,         61
.equ SYS_getdents64,    217
.equ SYS_clock_gettime, 228
.equ SYS_exit_group,    231
.equ SYS_getrandom,     318

.equ O_RDONLY,    0
.equ O_WRONLY,    1
.equ O_CREAT,     0x40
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

# ------------------------------------------------------------ small helpers --

# cstr reg, "text"   -> reg = pointer to a NUL-terminated literal
.macro cstr reg, text
    .pushsection .rodata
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

# Define an exported function (controllers, middleware, jobs, tasks)
.macro action name
    .text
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
.macro current_prefix
.endm
.macro current_group_mw
.endm

# route_group "/prefix", mw1, mw2 ...     ...routes...     end_group
.macro route_group prefix, mw:vararg
    .purgem current_prefix
    .macro current_prefix
        .ascii "\prefix"
    .endm
    .purgem current_group_mw
    .macro current_group_mw
        .irp m, \mw
            .ifnb \m
                .quad \m
            .endif
        .endr
    .endm
.endm

.macro end_group
    .purgem current_prefix
    .macro current_prefix
    .endm
    .purgem current_group_mw
    .macro current_group_mw
    .endm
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
    .pushsection asmvel_routes, "aw", @progbits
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
    .pushsection asmvel_global_mw, "aw", @progbits
    .balign 8
    .quad \mw
    .popsection
.endm

# ------------------------------------------------------------- jobs & cron --
# job "SendWelcomeEmail", SendWelcomeEmail     handler(rdi=payload, rsi=len)
.macro job name, handler
    .pushsection .rodata
    .Ljn\@: .asciz "\name"
    .popsection
    .pushsection asmvel_jobs, "aw", @progbits
    .balign 8
    .quad .Ljn\@, \handler
    .popsection
.endm

# schedule 60, PruneSessions, "prune-sessions"   (every N seconds)
.macro schedule seconds, handler, name
    .pushsection .rodata
    .Lsn\@: .asciz "\name"
    .popsection
    .pushsection asmvel_schedule, "aw", @progbits
    .balign 8
    .quad \seconds, \handler, .Lsn\@
    .popsection
.endm

# ------------------------------------------------------------------ models --
# model Post, "posts", "title,body", "hidden,cols"
.macro model name, table, fillable, hidden=""
    .pushsection .rodata
    .Lmt\@: .asciz "\table"
    .Lmf\@: .asciz "\fillable"
    .Lmh\@: .asciz "\hidden"
    .balign 8
    .globl \name
    \name: .quad .Lmt\@, .Lmf\@, .Lmh\@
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

.macro flash key, text
    strlit rsi, rdx, "\text"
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
