use laravel::db::AnyTransaction;

pub async fn migrate(tx: &mut AnyTransaction<'_>) -> laravel::Result<()> {
    tx.schema()
        .create("authors", |table| {
            table.id();
            table.string("username");
            table.timestamps();
        })
        .await?;

    tx.schema()
        .create("chirps", |table| {
            table.id();
            table.string("text");
            table.foreign_id("author_id").constrained();
            table.timestamps();
        })
        .await
}
