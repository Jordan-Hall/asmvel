package main

import (
	"fmt"
	"os"

	"chirper-beego/internal/database"
)

func main() {
	dsn, err := database.MySQLDSN(os.Getenv("DATABASE_URL"))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	// Intended only for capture by the migration script, never for logging.
	fmt.Print(dsn)
}
