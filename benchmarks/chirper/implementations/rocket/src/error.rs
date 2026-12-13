use rocket::{Responder, serde::json::Json};
use sea_orm::DbErr;
use serde::Serialize;

#[derive(Serialize)]
struct ErrorBody {
    message: &'static str,
}

/// Application failures are 500s; Rocket handles parsing errors and missing routes.
#[derive(Responder)]
#[response(status = 500)]
pub struct ApiError(Json<ErrorBody>);

impl ApiError {
    pub fn missing_author() -> Self {
        rocket::error!("Chirp references a missing author");
        Self::internal()
    }

    fn internal() -> Self {
        Self(Json(ErrorBody {
            message: "Internal server error",
        }))
    }
}

impl From<DbErr> for ApiError {
    fn from(error: DbErr) -> Self {
        rocket::error!("Database operation failed: {error}");
        Self::internal()
    }
}
