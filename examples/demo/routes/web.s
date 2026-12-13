# routes/web.s - browser routes (session + CSRF protected)
.include "asmvel.inc"

global_middleware LogRequests

throttle PasswordForgotThrottle, 6, 60    # throttle:6,1 (forgot-password)
throttle PasswordResetThrottle, 6, 60     # throttle:6,1 (reset-password)
throttle VerifyThrottle, 6, 60

route GET, "/inertia-demo", HomeController_inertia,        "inertia.demo"
route PUT, "/inertia-demo", HomeController_inertia_update, "inertia.update"

route_group "", av_mw_session, av_mw_locale, av_mw_csrf
    route GET,  "/",             HomeController_index, "home"
    route GET,  "/hello/{name}", HomeController_hello, "hello"

    route GET,  "/login",        AuthController_showLogin,    "login",    av_mw_guest
    route POST, "/login",        AuthController_login,        "",         av_mw_guest
    route GET,  "/register",     AuthController_showRegister, "register", av_mw_guest
    route POST, "/register",     AuthController_register,     "",         av_mw_guest

    route GET,  "/forgot-password",         PasswordReset_create, "password.request", av_mw_guest
    route POST, "/forgot-password",         PasswordReset_store,  "password.email",   av_mw_guest, PasswordForgotThrottle
    route GET,  "/reset-password/{token}",  PasswordReset_edit,   "password.reset",   av_mw_guest
    route POST, "/reset-password",          PasswordReset_update, "password.store",   av_mw_guest, PasswordResetThrottle

    route GET,  "/verify-email",                     Verify_notice, "verification.notice", av_mw_auth
    route GET,  "/verify-email/{id}/{hash}",         Verify_verify, "verification.verify", av_mw_auth, av_mw_signed, VerifyThrottle
    route POST, "/email/verification-notification",  Verify_send,   "verification.send",   av_mw_auth, VerifyThrottle

    route GET,    "/profile",   Profile_edit,     "profile.edit",    av_mw_auth
    route PATCH,  "/profile",   Profile_update,   "profile.update",  av_mw_auth
    route PUT,    "/password",  Profile_password, "password.update", av_mw_auth
    route DELETE, "/profile",   Profile_destroy,  "profile.destroy", av_mw_auth

    route GET,    "/dashboard",  DashboardController_index, "dashboard",     av_mw_auth, av_mw_verified
    route POST,   "/notes",      NoteController_store,      "notes.store",   av_mw_auth, av_mw_verified
    route DELETE, "/notes/{id}", NoteController_destroy,    "notes.destroy", av_mw_auth, av_mw_verified
    route POST,   "/logout",     AuthController_logout,     "logout",        av_mw_auth
end_group
