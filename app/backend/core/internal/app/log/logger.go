package log

import (
	"log/slog"
	"os"
)

// New returns the service logger: JSON lines on stdout.
func New() *slog.Logger {
	return slog.New(slog.NewJSONHandler(os.Stdout, nil))
}
