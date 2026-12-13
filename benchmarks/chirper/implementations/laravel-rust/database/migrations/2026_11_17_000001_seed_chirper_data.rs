use laravel::db::{self, AnyTransaction, values};

pub async fn migrate(_tx: &mut AnyTransaction<'_>) -> laravel::Result<()> {
    let timestamp = "2026-01-01 00:00:00";

    for id in 1_i64..=10 {
        db::table("authors")
            .insert(values! {
                id: id,
                username: format!("author{id}"),
                created_at: timestamp,
                updated_at: timestamp,
            })
            .await?;
    }

    for id in 1_i64..=200 {
        db::table("chirps")
            .insert(values! {
                id: id,
                text: format!("Chirp {id}"),
                author_id: ((id - 1) % 10) + 1,
                created_at: timestamp,
                updated_at: timestamp,
            })
            .await?;
    }

    Ok(())
}
