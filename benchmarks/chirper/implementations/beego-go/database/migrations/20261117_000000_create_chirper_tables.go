package main

import "github.com/beego/beego/v2/client/orm/migration"

type CreateChirperTables struct {
	migration.Migration
}

func init() {
	m := &CreateChirperTables{}
	m.Created = "20261117_000000"
	if err := migration.Register("CreateChirperTables_20261117_000000", m); err != nil {
		panic(err)
	}
}

func (m *CreateChirperTables) Up() {
	m.SQL(`CREATE TABLE authors (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(255) NOT NULL,
    created_at TIMESTAMP NULL DEFAULT NULL,
    updated_at TIMESTAMP NULL DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`)

	m.SQL(`CREATE TABLE chirps (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    text VARCHAR(255) NOT NULL,
    author_id BIGINT UNSIGNED NOT NULL,
    created_at TIMESTAMP NULL DEFAULT NULL,
    updated_at TIMESTAMP NULL DEFAULT NULL,
    INDEX chirps_author_id_index (author_id),
    CONSTRAINT chirps_author_id_foreign FOREIGN KEY (author_id) REFERENCES authors (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`)
}

func (m *CreateChirperTables) Down() {
	m.SQL("DROP TABLE chirps")
	m.SQL("DROP TABLE authors")
}
