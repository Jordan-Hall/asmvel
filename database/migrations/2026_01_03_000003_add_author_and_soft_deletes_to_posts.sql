ALTER TABLE posts ADD COLUMN user_id INTEGER REFERENCES users (id) ON DELETE SET NULL;
ALTER TABLE posts ADD COLUMN deleted_at TEXT;
CREATE INDEX posts_user_id_index ON posts (user_id);
-- @down
DROP INDEX posts_user_id_index;
ALTER TABLE posts DROP COLUMN deleted_at;
ALTER TABLE posts DROP COLUMN user_id;
