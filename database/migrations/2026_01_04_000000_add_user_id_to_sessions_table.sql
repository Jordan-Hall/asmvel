ALTER TABLE sessions ADD COLUMN user_id INTEGER;
CREATE INDEX sessions_user_id_index ON sessions (user_id);
-- @down
DROP INDEX sessions_user_id_index;
ALTER TABLE sessions DROP COLUMN user_id;
