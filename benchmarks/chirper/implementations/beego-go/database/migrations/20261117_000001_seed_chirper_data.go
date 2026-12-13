package main

import (
	"fmt"
	"strings"

	"github.com/beego/beego/v2/client/orm/migration"
)

type SeedChirperData struct {
	migration.Migration
}

func init() {
	m := &SeedChirperData{}
	m.Created = "20261117_000001"
	if err := migration.Register("SeedChirperData_20261117_000001", m); err != nil {
		panic(err)
	}
}

func (m *SeedChirperData) Up() {
	const timestamp = "'2026-01-01 00:00:00'"
	authors := make([]string, 0, 10)
	for id := 1; id <= 10; id++ {
		authors = append(authors, fmt.Sprintf("(%d, 'author%d', %s, %s)", id, id, timestamp, timestamp))
	}
	m.SQL("INSERT INTO authors (id, username, created_at, updated_at) VALUES " + strings.Join(authors, ", "))

	chirps := make([]string, 0, 200)
	for id := 1; id <= 200; id++ {
		chirps = append(chirps, fmt.Sprintf("(%d, 'Chirp %d', %d, %s, %s)", id, id, (id-1)%10+1, timestamp, timestamp))
	}
	m.SQL("INSERT INTO chirps (id, text, author_id, created_at, updated_at) VALUES " + strings.Join(chirps, ", "))
}

func (m *SeedChirperData) Down() {
	m.SQL("DELETE FROM chirps WHERE id BETWEEN 1 AND 200")
	m.SQL("DELETE FROM authors WHERE id BETWEEN 1 AND 10")
}
