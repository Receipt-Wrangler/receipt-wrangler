//go:build dbengines

package testdb

import (
	"errors"
	"fmt"
	"io"
	"os"
	"os/user"
	"receipt-wrangler/api/internal/structs"
	"strconv"

	embeddedpostgres "github.com/fergusstrange/embedded-postgres/v2"
)

// PostgresUserEnv names the OS account PostgreSQL runs as when the tests run as
// root, which PostgreSQL refuses to run as. CI's test container is root.
const PostgresUserEnv = "RW_TEST_POSTGRES_USER"

var postgresServer *embeddedpostgres.EmbeddedPostgres

func init() {
	register(Postgres, startPostgres, stopPostgres)
}

// startPostgres starts a disposable PostgreSQL 16 on a free port. The first
// start downloads the server; later ones reuse the library's cache.
func startPostgres() (structs.DatabaseConfig, error) {
	config := embeddedpostgres.DefaultConfig().
		Version(embeddedpostgres.V16).
		Port(0).
		Logger(io.Discard)

	if os.Geteuid() == 0 {
		account, err := postgresAccount()
		if err != nil {
			return structs.DatabaseConfig{}, err
		}
		config = config.RunAs(account)
	}

	server := embeddedpostgres.NewDatabase(config)
	if err := server.Start(); err != nil {
		return structs.DatabaseConfig{}, fmt.Errorf("%w\n%s", err, server.Logs())
	}
	postgresServer = server

	return structs.DatabaseConfig{
		Engine:   "postgresql",
		Host:     "127.0.0.1",
		Port:     int(server.GetPort()),
		User:     "postgres",
		Password: "postgres",
		Name:     "postgres",
	}, nil
}

func postgresAccount() (embeddedpostgres.User, error) {
	name := os.Getenv(PostgresUserEnv)
	if name == "" {
		return embeddedpostgres.User{}, errors.New(
			"PostgreSQL cannot run as root: set " + PostgresUserEnv + " to an existing non-root user",
		)
	}

	account, err := user.Lookup(name)
	if err != nil {
		return embeddedpostgres.User{}, fmt.Errorf("%s=%s: %w", PostgresUserEnv, name, err)
	}

	uid, err := strconv.ParseUint(account.Uid, 10, 32)
	if err != nil {
		return embeddedpostgres.User{}, err
	}
	gid, err := strconv.ParseUint(account.Gid, 10, 32)
	if err != nil {
		return embeddedpostgres.User{}, err
	}

	return embeddedpostgres.User{UID: uint32(uid), GID: uint32(gid)}, nil
}

func stopPostgres() error {
	if postgresServer == nil {
		return nil
	}

	err := postgresServer.Close()
	postgresServer = nil
	return err
}
