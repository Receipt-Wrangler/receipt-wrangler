//go:build dbengines

package testdb

import (
	"fmt"
	"net"
	"receipt-wrangler/api/internal/structs"

	sqle "github.com/dolthub/go-mysql-server"
	"github.com/dolthub/go-mysql-server/memory"
	"github.com/dolthub/go-mysql-server/server"
	"github.com/dolthub/go-mysql-server/sql"
)

const mySqlDatabaseName = "receipt_wrangler_test"

var mySqlServer *server.Server

func init() {
	register(MySQL, startMySql, stopMySql)
}

// startMySql serves an empty in-memory go-mysql-server database over the MySQL
// wire protocol on a free port, for the API's own MySQL driver to connect to.
//
// It emulates MySQL 8, not MariaDB, and its limits are its own: transactions
// are no-ops, so a rollback undoes nothing.
func startMySql() (structs.DatabaseConfig, error) {
	database := memory.NewDatabase(mySqlDatabaseName)
	database.BaseDatabase.EnablePrimaryKeyIndexes()
	provider := memory.NewDBProvider(database)

	config := server.Config{Protocol: "tcp", Address: "127.0.0.1:0"}
	mySql, err := server.NewServer(config, sqle.NewDefault(provider), sql.NewContext, memory.NewSessionBuilder(provider), nil)
	if err != nil {
		return structs.DatabaseConfig{}, err
	}

	address, ok := mySql.Listener.Addr().(*net.TCPAddr)
	if !ok {
		mySql.Close()
		return structs.DatabaseConfig{}, fmt.Errorf("unexpected listener address %v", mySql.Listener.Addr())
	}

	go mySql.Start()
	mySqlServer = mySql

	return structs.DatabaseConfig{
		Engine: "mysql",
		Host:   "127.0.0.1",
		Port:   address.Port,
		User:   "root",
		Name:   mySqlDatabaseName,
	}, nil
}

func stopMySql() error {
	if mySqlServer == nil {
		return nil
	}

	err := mySqlServer.Close()
	mySqlServer = nil
	return err
}
