# routes/web.s - browser routes (session + CSRF protected)
.include "asmvel.inc"

global_middleware LogRequests

route_group "", av_mw_session, av_mw_csrf
    route GET,  "/",             HomeController_index, "home"
    route GET,  "/hello/{name}", HomeController_hello, "hello"

    route GET,  "/login",        AuthController_showLogin,    "login",    av_mw_guest
    route POST, "/login",        AuthController_login,        "",         av_mw_guest
    route GET,  "/register",     AuthController_showRegister, "register", av_mw_guest
    route POST, "/register",     AuthController_register,     "",         av_mw_guest

    route GET,    "/dashboard",  DashboardController_index, "dashboard",     av_mw_auth
    route POST,   "/notes",      NoteController_store,      "notes.store",   av_mw_auth
    route DELETE, "/notes/{id}", NoteController_destroy,    "notes.destroy", av_mw_auth
    route POST,   "/logout",     AuthController_logout,     "logout",        av_mw_auth
end_group
