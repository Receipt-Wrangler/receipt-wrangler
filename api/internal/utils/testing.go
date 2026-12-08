package utils

import (
	"testing"
	"time"
)

func PrintTestError(t *testing.T, actual any, expected any) {
	t.Errorf("Expected %s, but got %s", expected, actual)
}

// RequireFinishesWithin runs run and fails the test if it has not returned
// within limit. Use it where a regression would hang rather than fail, so the
// failure names the test instead of only tripping the package's -timeout. run
// executes on another goroutine, so it must not call t.Fatal; assert on what it
// produced after this returns. On failure the goroutine is left behind.
func RequireFinishesWithin(t *testing.T, limit time.Duration, run func()) {
	t.Helper()
	done := make(chan struct{})
	go func() {
		defer close(done)
		run()
	}()

	select {
	case <-done:
	case <-time.After(limit):
		t.Fatalf("still running after %s", limit)
	}
}
