use anyhow::{Context, bail};
use clap::{Parser, Subcommand};
use migration::{Migrator, MigratorTrait};
use sea_orm::{ConnectOptions, Database};

#[derive(Parser)]
#[command(about = "Read-only Chirper API using Rocket and SeaORM")]
struct Cli {
    #[command(subcommand)]
    command: Option<Command>,
}

#[derive(Subcommand)]
enum Command {
    /// Start the HTTP server (the default).
    Serve,
    /// Apply pending schema and fixture migrations, then exit.
    Migrate,
}

#[rocket::main]
async fn main() -> anyhow::Result<()> {
    let cli = Cli::parse();
    match dotenvy::dotenv() {
        Ok(_) => {}
        Err(error) if error.not_found() => {}
        Err(error) => return Err(error).context("Could not load .env"),
    }

    let url = std::env::var("DATABASE_URL").context("DATABASE_URL is required")?;
    if !url.starts_with("mysql://") {
        bail!("DATABASE_URL must use MySQL");
    }

    let mut options = ConnectOptions::new(url);
    options.sqlx_logging(false);
    let db = Database::connect(options).await.map_err(|_| {
        anyhow::anyhow!("Could not connect to MySQL; check DATABASE_URL and server availability")
    })?;

    match cli.command.unwrap_or(Command::Serve) {
        Command::Migrate => {
            let result = Migrator::up(&db, None).await;
            db.close().await?;
            result.context("Migration failed")?;
        }
        Command::Serve => {
            let mut app = chirper_rocket::application(db.clone());
            // Cloud supplies PORT rather than Rocket's ROCKET_PORT.
            if let Ok(port) = std::env::var("PORT") {
                let port: u16 = port.parse().context("PORT must be a valid TCP port")?;
                let figment = app.figment().clone().merge(("port", port));
                app = app.configure(figment);
            }

            // Rocket owns signal handling and graceful request draining.
            let result = app.launch().await;
            db.close().await?;
            result?;
        }
    }

    Ok(())
}
