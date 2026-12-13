-- Demo user: test@example.com / password
INSERT INTO users (name, email, email_verified_at, password) VALUES ('Test User', 'test@example.com', CURRENT_TIMESTAMP, 'pbkdf2_sha256$600000$147f289208cc7e3ec693d7de469f977b$e8b6523bb967383c9afc0bf59d8230c7f45a64671acb419679091fb8893eabc0');

INSERT INTO posts (title, body) VALUES
    ('Hello from assembly', 'This row was rendered by a template engine written in x86-64.'),
    ('No runtime, no GC', 'Every request is handled by a forked process with a bump allocator.');
