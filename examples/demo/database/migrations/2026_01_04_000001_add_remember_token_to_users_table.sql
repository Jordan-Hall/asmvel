ALTER TABLE users ADD COLUMN remember_token TEXT;
-- @down
ALTER TABLE users DROP COLUMN remember_token;
