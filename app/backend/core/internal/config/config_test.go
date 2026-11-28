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
	require.NoError(t, os.WriteFile(file, []byte(`
grpc:
  addr: 127.0.0.1:8080
mongo:
  uri: mongodb://127.0.0.1:27017
  database: matiapay
face:
  addr: 127.0.0.1:50051
jcc:
  url: https://gateway-test.jcc.com.cy/payment/rest
  username: file-api
  password: file-password
app_attest:
  app_id: TEAMID0000.com.matiapay.merchant
  development: true
merchant:
  tokens:
    file-token: merchant-file
decision:
  min_liveness: 0.5
  min_depth: 0.5
  accept: 0.6
  reject: 0.4
  min_margin: 0.1
  face_only_limit_minor: 5000
`), 0o600))

	fromFile := func() *config.AppConfig {
		return &config.AppConfig{
			GRPC:      config.GRPC{Addr: "127.0.0.1:8080"},
			Mongo:     config.Mongo{URI: "mongodb://127.0.0.1:27017", Database: "matiapay"},
			Face:      config.Face{Addr: "127.0.0.1:50051"},
			JCC:       config.JCC{URL: "https://gateway-test.jcc.com.cy/payment/rest", Username: "file-api", Password: "file-password"},
			AppAttest: config.AppAttest{AppID: "TEAMID0000.com.matiapay.merchant", Development: true},
			Merchant:  config.Merchant{Tokens: map[string]string{"file-token": "merchant-file"}},
			Decision: config.Decision{
				MinLiveness: 0.5, MinDepth: 0.5, Accept: 0.6, Reject: 0.4, MinMargin: 0.1, FaceOnlyLimitMinor: 5000,
			},
		}
	}

	// Everything a container sets: there is no file in the image.
	environment := map[string]string{
		"GRPC_ADDR":                      "[::]:8080",
		"MONGO_URI":                      "mongodb://mongo.internal:27017",
		"MONGO_DATABASE":                 "matiapay",
		"FACE_ADDR":                      "face.internal:50051",
		"JCC_URL":                        "https://gateway.jcc.com.cy/payment/rest",
		"JCC_USERNAME":                   "env-api",
		"JCC_PASSWORD":                   "env-password",
		"APP_ATTEST_APP_ID":              "TEAMID0000.com.matiapay.merchant",
		"MERCHANT_TOKENS":                "env-token:merchant-env,second-token:merchant-second",
		"DECISION_MIN_LIVENESS":          "0.7",
		"DECISION_MIN_DEPTH":             "0.7",
		"DECISION_ACCEPT":                "0.65",
		"DECISION_REJECT":                "0.45",
		"DECISION_MIN_MARGIN":            "0.15",
		"DECISION_FACE_ONLY_LIMIT_MINOR": "3000",
	}

	tests := []struct {
		name    string
		env     map[string]string
		want    *config.AppConfig
		wantErr string
	}{
		{
			name: "file only",
			env:  map[string]string{"CONFIG_PATH": file},
			want: fromFile(),
		},
		{
			name: "environment overrides the file",
			env:  map[string]string{"CONFIG_PATH": file, "GRPC_ADDR": "[::]:8080", "DECISION_ACCEPT": "0.7"},
			want: func() *config.AppConfig {
				cfg := fromFile()
				cfg.GRPC.Addr = "[::]:8080"
				cfg.Decision.Accept = 0.7

				return cfg
			}(),
		},
		{
			name: "environment only, as in a container",
			env:  environment,
			want: &config.AppConfig{
				GRPC:      config.GRPC{Addr: "[::]:8080"},
				Mongo:     config.Mongo{URI: "mongodb://mongo.internal:27017", Database: "matiapay"},
				Face:      config.Face{Addr: "face.internal:50051"},
				JCC:       config.JCC{URL: "https://gateway.jcc.com.cy/payment/rest", Username: "env-api", Password: "env-password"},
				AppAttest: config.AppAttest{AppID: "TEAMID0000.com.matiapay.merchant"},
				Merchant: config.Merchant{Tokens: map[string]string{
					"env-token": "merchant-env", "second-token": "merchant-second",
				}},
				Decision: config.Decision{
					MinLiveness: 0.7, MinDepth: 0.7, Accept: 0.65, Reject: 0.45, MinMargin: 0.15, FaceOnlyLimitMinor: 3000,
				},
			},
		},
		{
			name:    "accept threshold below reject",
			env:     map[string]string{"CONFIG_PATH": file, "DECISION_ACCEPT": "0.3"},
			wantErr: "invalid config",
		},
		{
			name:    "merchant token without a merchant",
			env:     map[string]string{"CONFIG_PATH": file, "MERCHANT_TOKENS": "token:"},
			wantErr: "invalid config",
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
			t.Setenv("APP_ATTEST_DEVELOPMENT", "")
			for key := range environment {
				t.Setenv(key, "")
			}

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
