CREATE TABLE cache (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL,
    expiration INTEGER NOT NULL
) WITHOUT ROWID;
CREATE INDEX cache_expiration_index ON cache (expiration);
-- @down
DROP TABLE cache;
