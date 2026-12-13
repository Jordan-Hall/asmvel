use sea_orm_migration::{
    prelude::*,
    sea_orm::{ConnectionTrait, TransactionTrait},
};

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        let transaction = manager.get_connection().begin().await?;
        let timestamp = "2026-01-01 00:00:00";

        let mut authors = Query::insert()
            .into_table(Alias::new("authors"))
            .columns(["id", "username", "created_at", "updated_at"].map(Alias::new))
            .to_owned();

        for id in 1_i64..=10 {
            authors.values_panic([
                id.into(),
                format!("author{id}").into(),
                timestamp.into(),
                timestamp.into(),
            ]);
        }
        transaction.execute(&authors).await?;

        let mut chirps = Query::insert()
            .into_table(Alias::new("chirps"))
            .columns(["id", "text", "author_id", "created_at", "updated_at"].map(Alias::new))
            .to_owned();

        for id in 1_i64..=200 {
            chirps.values_panic([
                id.into(),
                format!("Chirp {id}").into(),
                (((id - 1) % 10) + 1).into(),
                timestamp.into(),
                timestamp.into(),
            ]);
        }
        transaction.execute(&chirps).await?;
        transaction.commit().await
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        let transaction = manager.get_connection().begin().await?;

        for (table, last_id) in [("chirps", 200_i64), ("authors", 10)] {
            transaction
                .execute(
                    Query::delete()
                        .from_table(Alias::new(table))
                        .and_where(Expr::col(Alias::new("id")).between(1_i64, last_id)),
                )
                .await?;
        }

        transaction.commit().await
    }
}
