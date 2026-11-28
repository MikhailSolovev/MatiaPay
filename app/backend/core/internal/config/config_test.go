package config_test

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
)

func TestNew(t *testing.T) {
	file := filepath.Join(t.TempDir(), "config.yaml")
	require.NoError(t, os.WriteFile(file, []byte("grpc:\n  addr: 127.0.0.1:8080\n"), 0o600))

	tests := []struct {
		name    string
		env     map[string]string
		want    *config.AppConfig
		wantErr string
	}{
		{
			name: "file only",
			env:  map[string]string{"CONFIG_PATH": file},
			want: &config.AppConfig{GRPC: config.GRPC{Addr: "127.0.0.1:8080"}},
		},
		{
			name: "environment overrides the file",
			env:  map[string]string{"CONFIG_PATH": file, "GRPC_ADDR": "[::]:8080"},
			want: &config.AppConfig{GRPC: config.GRPC{Addr: "[::]:8080"}},
		},
		{
			name: "environment only, as in a container",
			env:  map[string]string{"GRPC_ADDR": "[::]:8080"},
			want: &config.AppConfig{GRPC: config.GRPC{Addr: "[::]:8080"}},
		},
		{
			name:    "nothing set",
			wantErr: "invalid config",
		},
		{
			name:    "missing file",
			env:     map[string]string{"CONFIG_PATH": file + ".missing"},
			wantErr: "read config",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			// Empty first, so the developer's own environment does not leak into the test.
			t.Setenv("CONFIG_PATH", "")
			t.Setenv("GRPC_ADDR", "")
			for key, value := range tt.env {
				t.Setenv(key, value)
			}

			got, err := config.New()
			if tt.wantErr != "" {
				require.ErrorContains(t, err, tt.wantErr)

				return
			}

			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}
