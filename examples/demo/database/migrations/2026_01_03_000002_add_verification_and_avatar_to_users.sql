ALTER TABLE users ADD COLUMN email_verified_at TEXT;
ALTER TABLE users ADD COLUMN avatar TEXT;
-- @down
ALTER TABLE users DROP COLUMN avatar;
ALTER TABLE users DROP COLUMN email_verified_at;
