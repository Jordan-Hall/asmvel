CREATE TABLE sessions (
    id TEXT PRIMARY KEY,
    payload TEXT NOT NULL,
    last_activity INTEGER NOT NULL
);
CREATE INDEX sessions_last_activity_index ON sessions (last_activity);
-- @down
DROP TABLE sessions;
