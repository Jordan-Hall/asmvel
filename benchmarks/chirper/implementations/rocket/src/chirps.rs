// Rocket's UriDisplayQuery derive emits a redundant borrow in generated code.
#![allow(clippy::needless_borrows_for_generic_args)]

use chrono::{DateTime, Utc};
use rocket::{FromForm, State, UriDisplayQuery, get, serde::json::Json, uri};
use sea_orm::{DatabaseConnection, EntityTrait, PaginatorTrait, QueryOrder};
use serde::Serialize;

use crate::{
    error::ApiError,
    models::{author, chirp},
};

const PAGE_SIZE: u64 = 50;
// Bound offsets to the signed range used by the database driver.
const MAX_PAGE: isize = isize::MAX / PAGE_SIZE as isize;

#[derive(FromForm, UriDisplayQuery)]
pub struct PageQuery {
    #[field(default = 1, validate = range(1..=MAX_PAGE))]
    page: u64,
}

#[derive(Serialize)]
pub struct AuthorResponse {
    id: i64,
    username: String,
    created_at: DateTime<Utc>,
    updated_at: DateTime<Utc>,
}

#[derive(Serialize)]
pub struct ChirpResponse {
    id: i64,
    text: String,
    author_id: i64,
    created_at: DateTime<Utc>,
    updated_at: DateTime<Utc>,
    author: AuthorResponse,
}

#[derive(Serialize)]
pub struct Page {
    count: u64,
    next: Option<String>,
    previous: Option<String>,
    results: Vec<ChirpResponse>,
}

impl TryFrom<(chirp::Model, Option<author::Model>)> for ChirpResponse {
    type Error = ApiError;

    fn try_from((chirp, author): (chirp::Model, Option<author::Model>)) -> Result<Self, ApiError> {
        let author = author.ok_or_else(ApiError::missing_author)?;

        Ok(Self {
            id: chirp.id,
            text: chirp.text,
            author_id: chirp.author_id,
            created_at: chirp.created_at.and_utc(),
            updated_at: chirp.updated_at.and_utc(),
            author: AuthorResponse {
                id: author.id,
                username: author.username,
                created_at: author.created_at.and_utc(),
                updated_at: author.updated_at.and_utc(),
            },
        })
    }
}

fn page_link(page: u64) -> String {
    uri!("/api/v1", index(query = PageQuery { page })).to_string()
}

#[get("/chirps?<query..>")]
pub async fn index(
    db: &State<DatabaseConnection>,
    query: PageQuery,
) -> Result<Option<Json<Page>>, ApiError> {
    let paginator = chirp::Entity::find()
        .order_by_desc(chirp::Column::Id)
        .find_also_related(author::Entity)
        .paginate(db.inner(), PAGE_SIZE);

    let count = paginator.num_items().await?;
    let last_page = count.div_ceil(PAGE_SIZE).max(1);
    let page = query.page;

    if page > last_page {
        return Ok(None);
    }

    let results = paginator
        .fetch_page(page - 1)
        .await?
        .into_iter()
        .map(ChirpResponse::try_from)
        .collect::<Result<_, _>>()?;

    Ok(Some(Json(Page {
        count,
        next: (page < last_page).then(|| page_link(page + 1)),
        previous: (page > 1).then(|| page_link(page - 1)),
        results,
    })))
}

#[get("/chirps/<id>")]
pub async fn show(
    db: &State<DatabaseConnection>,
    id: i64,
) -> Result<Option<Json<ChirpResponse>>, ApiError> {
    let row = chirp::Entity::find_by_id(id)
        .find_also_related(author::Entity)
        .one(db.inner())
        .await?;

    Ok(row.map(ChirpResponse::try_from).transpose()?.map(Json))
}
