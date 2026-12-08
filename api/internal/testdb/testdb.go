// Package testdb runs a test against every database engine the API supports,
// not only the SQLite database each package's tests use.
//
// A test opts in by wrapping its body in ForEachEngine. The body then runs once
// per engine, as a subtest named after it:
//
//   - sqlite, always, on the package's own test database;
//   - postgresql, on a real PostgreSQL server (embedded-postgres);
//   - mysql, on go-mysql-server, an in-memory engine that emulates MySQL 8 and
//     speaks its wire protocol, reached through the API's own MySQL driver.
//
// postgresql and mysql are only built with the dbengines build tag, so a plain
// `go test` downloads nothing and needs no extra system packages:
//
//	go test -tags dbengines,gms_pure_go ./...
//
// Without the tag those subtests skip and say how to run them. With it, an
// engine that cannot start fails the test: CI must never pass by skipping one.
//
// Only test files may import this package, so the API binary never links an
// engine.
package testdb

import (
	"fmt"
	"receipt-wrangler/api/internal/structs"
	"sync"
	"testing"

	"gorm.io/gorm"
)

// The engines a test runs on besides SQLite, in the order it runs on them.
const (
	Postgres = "postgresql"
	MySQL    = "mysql"
)

var otherEngines = []string{Postgres, MySQL}

// Target is how the package under test is pointed at a database. The caller
// supplies it so this package never imports the package under test, which
// would be an import cycle for that package's own tests. A test process uses
// one Target.
type Target struct {
	// Open opens a connection to the database described.
	Open func(dbConfig structs.DatabaseConfig) (*gorm.DB, error)
	// Use makes the package under test use db, returning a function that
	// restores what it used before.
	Use func(db *gorm.DB) (restore func())
	// Migrate creates the schema in the database in use. It runs once per
	// engine per test process.
	Migrate func() error
	// Reset empties the database in use. It runs before every subtest.
	Reset func()
}

// engine is a database server started at most once per test process.
type engine struct {
	start func() (structs.DatabaseConfig, error)
	stop  func() error
}

var (
	engines = map[string]*engine{}

	connectionsMutex sync.Mutex
	connections      = map[string]*connection{}
)

type connection struct {
	db  *gorm.DB
	err error
}

// register makes an engine available. The engine files call it from init.
func register(name string, start func() (structs.DatabaseConfig, error), stop func() error) {
	engines[name] = &engine{start: start, stop: stop}
}

// ForEachEngine runs run once per engine, each as a subtest named after it.
func ForEachEngine(t *testing.T, target Target, run func(t *testing.T)) {
	t.Helper()

	t.Run("sqlite", func(t *testing.T) {
		target.Reset()
		run(t)
	})

	for _, name := range otherEngines {
		t.Run(name, func(t *testing.T) {
			if _, built := engines[name]; !built {
				t.Skipf("%s is not built: run with -tags dbengines,gms_pure_go", name)
			}

			db, err := connect(name, target)
			if err != nil {
				t.Fatal(err)
			}

			restore := target.Use(db)
			defer restore()

			target.Reset()
			run(t)
		})
	}
}

// connect starts the engine, opens it and migrates it, once per test process.
// A failure is kept, so every later test fails with it rather than retrying.
func connect(name string, target Target) (*gorm.DB, error) {
	connectionsMutex.Lock()
	defer connectionsMutex.Unlock()

	if existing, ok := connections[name]; ok {
		return existing.db, existing.err
	}

	db, err := startAndMigrate(name, target)
	connections[name] = &connection{db: db, err: err}
	return db, err
}

func startAndMigrate(name string, target Target) (*gorm.DB, error) {
	dbConfig, err := engines[name].start()
	if err != nil {
		return nil, fmt.Errorf("starting %s: %w", name, err)
	}

	db, err := target.Open(dbConfig)
	if err != nil {
		return nil, fmt.Errorf("opening %s: %w", name, err)
	}

	restore := target.Use(db)
	defer restore()

	if err := target.Migrate(); err != nil {
		return nil, fmt.Errorf("migrating %s: %w", name, err)
	}

	return db, nil
}

// Stop closes the connections and stops every engine this process started.
// Call it from TestMain's teardown.
func Stop() error {
	connectionsMutex.Lock()
	defer connectionsMutex.Unlock()

	var firstErr error
	for name, existing := range connections {
		if existing.db != nil {
			if sqlDb, err := existing.db.DB(); err == nil {
				sqlDb.Close()
			}
		}
		if err := engines[name].stop(); err != nil && firstErr == nil {
			firstErr = fmt.Errorf("stopping %s: %w", name, err)
		}
		delete(connections, name)
	}

	return firstErr
}
