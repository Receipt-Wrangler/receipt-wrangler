package testdb

import (
	"errors"
	"receipt-wrangler/api/internal/structs"
	"testing"

	"github.com/glebarez/sqlite"
	"gorm.io/gorm"
)

// fakeTarget records how often each hook runs, opening an in-memory SQLite
// database whatever it is asked for.
type fakeTarget struct {
	opens, uses, restores, migrations, resets int
	migrateErr                                error
}

func (fake *fakeTarget) target() Target {
	return Target{
		Open: func(structs.DatabaseConfig) (*gorm.DB, error) {
			fake.opens++
			return gorm.Open(sqlite.Open("file::memory:"), &gorm.Config{})
		},
		Use: func(*gorm.DB) func() {
			fake.uses++
			return func() { fake.restores++ }
		},
		Migrate: func() error {
			fake.migrations++
			return fake.migrateErr
		},
		Reset: func() { fake.resets++ },
	}
}

// registerFake registers an engine under name whose start returns startErr,
// and unregisters it when the test ends.
func registerFake(t *testing.T, name string, startErr error) (starts, stops *int) {
	starts, stops = new(int), new(int)
	register(name, func() (structs.DatabaseConfig, error) {
		*starts++
		return structs.DatabaseConfig{Engine: name}, startErr
	}, func() error {
		*stops++
		return nil
	})
	t.Cleanup(func() {
		connectionsMutex.Lock()
		delete(connections, name)
		connectionsMutex.Unlock()
		delete(engines, name)
	})
	return starts, stops
}

func TestConnect_StartsOpensAndMigratesOncePerProcess(t *testing.T) {
	starts, _ := registerFake(t, "fake-ok", nil)
	fake := &fakeTarget{}

	first, err := connect("fake-ok", fake.target())
	if err != nil {
		t.Fatal(err)
	}
	second, err := connect("fake-ok", fake.target())
	if err != nil {
		t.Fatal(err)
	}

	if first != second {
		t.Error("the second connect opened a new database instead of reusing the first")
	}
	if *starts != 1 || fake.opens != 1 || fake.migrations != 1 {
		t.Errorf("starts=%d opens=%d migrations=%d, want 1 each", *starts, fake.opens, fake.migrations)
	}
	if fake.uses != 1 || fake.restores != 1 {
		t.Errorf("migrating used the database %d times and restored %d, want 1 and 1", fake.uses, fake.restores)
	}
}

func TestConnect_KeepsAFailureInsteadOfRetrying(t *testing.T) {
	startErr := errors.New("no server")
	starts, _ := registerFake(t, "fake-broken", startErr)
	fake := &fakeTarget{}

	for range 2 {
		if _, err := connect("fake-broken", fake.target()); !errors.Is(err, startErr) {
			t.Fatalf("err = %v, want %v", err, startErr)
		}
	}
	if *starts != 1 {
		t.Errorf("starts = %d, want 1: a failed engine must not be retried by every test", *starts)
	}
	if fake.opens != 0 {
		t.Errorf("opens = %d, want 0 after a failed start", fake.opens)
	}
}

func TestConnect_MigrationFailureIsReported(t *testing.T) {
	registerFake(t, "fake-unmigrated", nil)
	migrateErr := errors.New("bad schema")
	fake := &fakeTarget{migrateErr: migrateErr}

	if _, err := connect("fake-unmigrated", fake.target()); !errors.Is(err, migrateErr) {
		t.Fatalf("err = %v, want %v", err, migrateErr)
	}
	if fake.restores != 1 {
		t.Errorf("restores = %d, want 1: a failed migration must still restore the database", fake.restores)
	}
}

func TestStop_StopsEveryStartedEngine(t *testing.T) {
	_, okStops := registerFake(t, "fake-ok", nil)
	_, brokenStops := registerFake(t, "fake-broken", errors.New("no server"))
	_, unusedStops := registerFake(t, "fake-unused", nil)
	fake := &fakeTarget{}

	connect("fake-ok", fake.target())
	connect("fake-broken", fake.target())

	if err := Stop(); err != nil {
		t.Fatal(err)
	}
	if *okStops != 1 || *brokenStops != 1 {
		t.Errorf("stops: ok=%d broken=%d, want 1 each", *okStops, *brokenStops)
	}
	if *unusedStops != 0 {
		t.Errorf("an engine that was never started was stopped %d times", *unusedStops)
	}
	if len(connections) != 0 {
		t.Errorf("connections left after Stop: %d", len(connections))
	}
}
