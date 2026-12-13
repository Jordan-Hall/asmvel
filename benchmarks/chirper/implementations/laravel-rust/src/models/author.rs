use laravel::model::model;
use laravel::time::Timestamp;

#[model]
pub struct Author {
    pub id: i64,
    pub username: String,
    pub created_at: Option<Timestamp>,
    pub updated_at: Option<Timestamp>,
}
