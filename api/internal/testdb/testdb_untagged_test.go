//go:build !dbengines

package testdb

import (
	"testing"
)

// Without the dbengines tag, only SQLite runs; the other engines skip, and say
// how to run them rather than passing silently.
func TestForEachEngine_WithoutTheTagRunsSqliteOnly(t *testing.T) {
	fake := &fakeTarget{}
	var ran []string

	t.Run("forEach", func(t *testing.T) {
		ForEachEngine(t, fake.target(), func(t *testing.T) {
			ran = append(ran, t.Name())
		})
	})

	if len(ran) != 1 || ran[0] != "TestForEachEngine_WithoutTheTagRunsSqliteOnly/forEach/sqlite" {
		t.Errorf("ran %v, want only the sqlite subtest", ran)
	}
	if fake.resets != 1 {
		t.Errorf("resets = %d, want 1: sqlite starts from an empty database", fake.resets)
	}
	if fake.opens != 0 || fake.uses != 0 {
		t.Errorf("opens=%d uses=%d: no other engine should be touched", fake.opens, fake.uses)
	}
}
