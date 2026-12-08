package repositories

import (
	"fmt"
	"os"
	"receipt-wrangler/api/internal/testdb"
	"testing"
)

// engineTarget points this package's tests at another database engine; a test
// opts in with testdb.ForEachEngine(t, engineTarget, ...).
var engineTarget = testdb.Target{
	Open:    OpenTestDb,
	Use:     UseDbForTests,
	Migrate: MakeMigrations,
	Reset:   TruncateTestDb,
}

func TestMain(m *testing.M) {
	code, err := run(m)
	if err != nil {
		fmt.Println(err)
	}
	os.Exit(code)
}

func run(m *testing.M) (code int, err error) {
	defer teardown()
	SetUpTestEnv()
	InitTestDb()
	MakeMigrations()
	return m.Run(), nil
}

func teardown() {
	if err := testdb.Stop(); err != nil {
		fmt.Println(err)
	}
	TestTeardown()
}
