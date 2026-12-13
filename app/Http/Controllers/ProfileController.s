# app/Http/Controllers/ProfileController.s - Breeze's profile page
#   GET    /profile    Profile_edit      (profile.edit)
#   PATCH  /profile    Profile_update    (profile.update)    name + email + optional avatar
#   PUT    /password   Profile_password  (password.update)   needs current_password
#   DELETE /profile    Profile_destroy   (profile.destroy)   needs current_password
.include "asmvel.inc"

controller Profile_edit
    sub rsp, 8
    view "profile.edit"
    add rsp, 8
    ret

controller Profile_update
    push rbx
    sub rsp, 48                       # binds: name, email, id
    validate "name:required|string|max:255;email:required|string|lowercase|email|max:255|unique:users,email,{auth};avatar:nullable|image|max:1024", 9f
    input "name"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp], rax
    mov [rsp + 8], rdx
    input "email"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    call av_auth_id
    mov [rsp + 32], rax
    mov [rsp + 40], rdx
    # a new address must be verified again
    cstr rdi, "UPDATE users SET name = ?1, email_verified_at = CASE WHEN email = ?2 THEN email_verified_at ELSE NULL END, email = ?2, updated_at = CURRENT_TIMESTAMP WHERE id = ?3"
    mov rsi, rsp
    mov edx, 3
    call av_db_run
    test eax, eax
    jz 1f
    strlit rsi, rdx, "The email has already been taken."
    cstr rdi, "email"
    call av_validation_fail
    jmp 9f
1:  cstr rdi, "avatar"                # $request->file('avatar')?->store('avatars', 'public')
    call av_file
    test rax, rax
    jz 2f
    mov rsi, rax
    cstr rdi, "avatars"
    call av_storage_put
    test rax, rax
    jz 2f
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov rax, [rsp + 32]
    mov [rsp + 16], rax
    mov rax, [rsp + 40]
    mov [rsp + 24], rax
    call delete_avatar                # Storage::disk('public')->delete($old)
    cstr rdi, "UPDATE users SET avatar = ?1 WHERE id = ?2"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
2:  flash "status", "Profile updated."
    redirect_route "profile.edit"
9:  add rsp, 48
    pop rbx
    ret

controller Profile_password
    push rbx
    sub rsp, 32
    validate "current_password:required|current_password;password:required|string|confirmed|min:8", 9f
    input "password"
    mov rdi, rax
    mov rsi, rdx
    call av_hash_password
    mov [rsp], rax
    mov [rsp + 8], rdx
    call av_auth_id
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    cstr rdi, "UPDATE users SET password = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    flash "status", "Password updated."
    redirect_route "profile.edit"
9:  add rsp, 32
    pop rbx
    ret

controller Profile_destroy
    push rbx
    sub rsp, 16
    validate "password:required|current_password", 9f
    call av_auth_id
    mov rdi, rax
    mov rsi, rdx
    call av_dup                       # outlives the session
    mov [rsp], rax
    mov [rsp + 8], rdx
    call delete_avatar
    call av_auth_logout
    cstr rdi, "DELETE FROM sessions WHERE user_id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    cstr rdi, "DELETE FROM users WHERE id = ?"   # notes cascade; posts keep a NULL author
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    flash "status", "Your account has been deleted."
    redirect_to "/"
9:  add rsp, 16
    pop rbx
    ret

# Delete the signed-in user's stored avatar file, if any
delete_avatar:
    sub rsp, 24
    call av_auth_id
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "SELECT avatar FROM users WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rdx, rdx
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call av_storage_delete
9:  add rsp, 24
    ret
