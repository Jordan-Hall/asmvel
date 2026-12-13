use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .create_table(
                Table::create()
                    .table(Authors::Table)
                    .col(
                        ColumnDef::new(Authors::Id)
                            .big_integer()
                            .not_null()
                            .auto_increment()
                            .primary_key(),
                    )
                    .col(ColumnDef::new(Authors::Username).string_len(255).not_null())
                    .col(ColumnDef::new(Authors::CreatedAt).date_time().not_null())
                    .col(ColumnDef::new(Authors::UpdatedAt).date_time().not_null())
                    .to_owned(),
            )
            .await?;

        manager
            .create_table(
                Table::create()
                    .table(Chirps::Table)
                    .col(
                        ColumnDef::new(Chirps::Id)
                            .big_integer()
                            .not_null()
                            .auto_increment()
                            .primary_key(),
                    )
                    .col(ColumnDef::new(Chirps::Text).string_len(255).not_null())
                    .col(ColumnDef::new(Chirps::AuthorId).big_integer().not_null())
                    .col(ColumnDef::new(Chirps::CreatedAt).date_time().not_null())
                    .col(ColumnDef::new(Chirps::UpdatedAt).date_time().not_null())
                    .index(
                        Index::create()
                            .name("chirps_author_id_index")
                            .col(Chirps::AuthorId),
                    )
                    .foreign_key(
                        ForeignKey::create()
                            .name("chirps_author_id_foreign")
                            .from(Chirps::Table, Chirps::AuthorId)
                            .to(Authors::Table, Authors::Id)
                            .on_delete(ForeignKeyAction::Restrict),
                    )
                    .to_owned(),
            )
            .await
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .drop_table(Table::drop().table(Chirps::Table).to_owned())
            .await?;
        manager
            .drop_table(Table::drop().table(Authors::Table).to_owned())
            .await
    }
}

#[derive(DeriveIden)]
enum Authors {
    Table,
    Id,
    Username,
    CreatedAt,
    UpdatedAt,
}

#[derive(DeriveIden)]
enum Chirps {
    Table,
    Id,
    Text,
    AuthorId,
    CreatedAt,
    UpdatedAt,
}
