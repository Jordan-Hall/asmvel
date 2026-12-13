use rocket::{Build, Rocket, get, http::Status, routes};
use sea_orm::DatabaseConnection;

mod chirps;
mod error;
pub mod models;

#[get("/up")]
fn health() -> Status {
    Status::Ok
}

pub fn application(db: DatabaseConnection) -> Rocket<Build> {
    rocket::build()
        .manage(db)
        .mount("/", routes![health])
        .mount("/api/v1", routes![chirps::index, chirps::show])
}
