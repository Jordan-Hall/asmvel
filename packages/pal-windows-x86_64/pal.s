# ============================================================================
#  packages/pal/targets/windows-x86_64/pal.s
#  Windows x86-64 Platform Abstraction Layer (PE/COFF, Win64 ABI, Winsock2,
#  Win32 CRT/kernel32, BCryptGenRandom).
#  Assemble with: x86_64-w64-mingw32-as pal.s -o pal.o
#  Link libs:     -lws2_32 -lbcrypt
# ============================================================================
.intel_syntax noprefix

.section .rodata
pal_target_str: .asciz "windows-x86_64 (PE/COFF, Win64 ABI, Winsock2 + BCrypt)"

.bss
.balign 8
wsa_data: .skip 512

.text

# SysV -> Win64 helper convention:
# Externally exported PAL functions follow Win64 ABI (rcx, rdx, r8, r9 + 32-byte shadow space).

.globl av_pal_target_name
av_pal_target_name:
    lea rax, [rip + pal_target_str]
    ret

.globl av_pal_net_init
av_pal_net_init:
    sub rsp, 40
    mov ecx, 0x0202                   # MAKEWORD(2, 2)
    lea rdx, [rip + wsa_data]
    call WSAStartup
    add rsp, 40
    ret

# av_pal_read(rcx=sock, rdx=buf, r8d=len) -> eax
.globl av_pal_read
av_pal_read:
    sub rsp, 40
    xor r9d, r9d                      # flags = 0
    call recv
    add rsp, 40
    ret

# av_pal_write(rcx=sock, rdx=buf, r8d=len) -> eax
.globl av_pal_write
av_pal_write:
    sub rsp, 40
    xor r9d, r9d                      # flags = 0
    call send
    add rsp, 40
    ret

# av_pal_close(rcx=sock) -> eax
.globl av_pal_close
av_pal_close:
    sub rsp, 40
    call closesocket
    add rsp, 40
    ret

# av_pal_socket_tcp() -> rax = SOCKET
.globl av_pal_socket_tcp
av_pal_socket_tcp:
    sub rsp, 40
    mov ecx, 2                        # AF_INET
    mov edx, 1                        # SOCK_STREAM
    mov r8d, 6                        # IPPROTO_TCP
    call socket
    add rsp, 40
    ret

# av_pal_random(rcx=buf, edx=len) -> eax (0 = ok)
.globl av_pal_random
av_pal_random:
    sub rsp, 40
    mov r8d, edx                      # cbBuffer
    mov rdx, rcx                      # pbBuffer
    xor ecx, ecx                      # hAlgorithm = NULL
    mov r9d, 2                        # BCRYPT_USE_SYSTEM_PREFERRED_RNG
    call BCryptGenRandom
    add rsp, 40
    ret

# av_pal_now() -> rax = unix epoch seconds
.globl av_pal_now
av_pal_now:
    sub rsp, 40
    xor ecx, ecx
    call _time64
    add rsp, 40
    ret

# av_pal_open(rcx=path, edx=flags, r8d=mode) -> eax = fd
.globl av_pal_open
av_pal_open:
    sub rsp, 40
    call _open
    add rsp, 40
    ret

# av_pal_file_read(ecx=fd, rdx=buf, r8d=len) -> eax
.globl av_pal_file_read
av_pal_file_read:
    sub rsp, 40
    call _read
    add rsp, 40
    ret

# av_pal_file_write(ecx=fd, rdx=buf, r8d=len) -> eax
.globl av_pal_file_write
av_pal_file_write:
    sub rsp, 40
    call _write
    add rsp, 40
    ret

# av_pal_file_close(ecx=fd) -> eax
.globl av_pal_file_close
av_pal_file_close:
    sub rsp, 40
    call _close
    add rsp, 40
    ret

# av_pal_mkdir(rcx=path) -> eax
.globl av_pal_mkdir
av_pal_mkdir:
    sub rsp, 40
    call _mkdir
    add rsp, 40
    ret

# av_pal_unlink(rcx=path) -> eax
.globl av_pal_unlink
av_pal_unlink:
    sub rsp, 40
    call _unlink
    add rsp, 40
    ret

# av_pal_rename(rcx=oldpath, rdx=newpath) -> eax
.globl av_pal_rename
av_pal_rename:
    sub rsp, 40
    call rename
    add rsp, 40
    ret

# av_pal_clock_ns() -> rax = monotonic nanoseconds (GetTickCount64 * 1e6)
.globl av_pal_clock_ns
av_pal_clock_ns:
    sub rsp, 40
    call GetTickCount64
    imul rax, rax, 1000000
    add rsp, 40
    ret

# av_pal_poll_wait(rcx=WSAPOLLFD*, edx=nfds, r8d=timeout_ms) -> eax
.globl av_pal_poll_wait
av_pal_poll_wait:
    sub rsp, 40
    call WSAPoll
    add rsp, 40
    ret

# av_pal_gpu_probe() -> eax: 1=NVIDIA CUDA, 2=AMD ROCm/HIP, 6=DirectX 12/DirectML, 0=CPU SIMD
.globl av_pal_gpu_probe
av_pal_gpu_probe:
    sub rsp, 40
    lea rcx, [rip + s_nvcuda_dll]
    call LoadLibraryA
    test rax, rax
    jnz 1f
    lea rcx, [rip + s_amdhip_dll]
    call LoadLibraryA
    test rax, rax
    jnz 2f
    lea rcx, [rip + s_d3d12_dll]
    call LoadLibraryA
    test rax, rax
    jnz 3f
    xor eax, eax
    jmp 9f
1:  mov eax, 1
    jmp 9f
2:  mov eax, 2
    jmp 9f
3:  mov eax, 6
9:  add rsp, 40
    ret

.section .rdata,"dr"
s_nvcuda_dll: .asciz "nvcuda.dll"
s_amdhip_dll: .asciz "amdhip64.dll"
s_d3d12_dll:  .asciz "d3d12.dll"
