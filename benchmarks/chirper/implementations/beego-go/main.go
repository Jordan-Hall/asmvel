package main

import (
	"os"
	"time"

	"chirper-beego/internal/database"
	_ "chirper-beego/routers"

	"github.com/beego/beego/v2/client/orm"
	"github.com/beego/beego/v2/core/logs"
	"github.com/beego/beego/v2/server/web"
	"github.com/beego/beego/v2/server/web/grace"
)

func main() {
	dsn, err := database.MySQLDSN(os.Getenv("DATABASE_URL"))
	if err != nil {
		logs.Critical("%v", err)
		os.Exit(1)
	}

	maxConnections := web.AppConfig.DefaultInt("db_max_connections", 10)
	if maxConnections < 1 {
		logs.Critical("DB_MAX_CONNECTIONS must be a positive integer")
		os.Exit(1)
	}

	orm.DefaultTimeLoc = time.UTC
	if err := orm.RegisterDataBase("default", "mysql", dsn,
		orm.MaxOpenConnections(maxConnections),
		orm.MaxIdleConnections(maxConnections),
		orm.ConnMaxLifetime(3*time.Minute),
	); err != nil {
		logs.Critical("register database: %v", err)
		os.Exit(1)
	}

	grace.DefaultTimeout = 10 * time.Second
	web.Run()
}
