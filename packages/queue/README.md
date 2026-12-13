# `asmvel/queue`

Background job queue and cron-style task scheduler backed by **database** or **Redis** (`QUEUE_CONNECTION=database|redis`), with exponential retry backoff, dead-letter `failed_jobs`, named queues (`--queue=mail,default`), and graceful worker shutdown.

## Install

```bash
anvil package:add queue
```

## CLI Commands

- `anvil queue:work [--once] [--queue=name]` — Process queued jobs.
- `anvil queue:failed` — List failed jobs.
- `anvil queue:retry <id|all>` / `anvil queue:forget <id>` / `anvil queue:flush`
- `anvil schedule:list` / `anvil schedule:run`
