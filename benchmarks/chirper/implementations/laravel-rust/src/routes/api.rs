use laravel::prelude::*;

use crate::http::handlers::chirps;

pub fn routes(route: &mut Router) {
    route.get("/chirps", chirps::index);
    route.get("/chirps/{chirp}", chirps::show);
}
