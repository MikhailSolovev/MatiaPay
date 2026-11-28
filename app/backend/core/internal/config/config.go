package config

import (
	"fmt"
	"os"

	"github.com/caarlos0/env/v11"
	"github.com/go-playground/validator/v10"
	"go.yaml.in/yaml/v3"
)

var validate = validator.New(validator.WithRequiredStructEnabled())

type AppConfig struct {
	GRPC GRPC `yaml:"grpc" envPrefix:"GRPC_"`
}

type GRPC struct {
	// Addr is the host:port the gRPC server listens on.
	Addr string `yaml:"addr" env:"ADDR" validate:"required"`
}

// New reads the YAML file named by CONFIG_PATH, when set, then lets environment
// variables override it: a container is configured by its environment alone.
func New() (*AppConfig, error) {
	var cfg AppConfig

	if path := os.Getenv("CONFIG_PATH"); path != "" {
		data, err := os.ReadFile(path) //nolint:gosec // the path comes from our own environment
		if err != nil {
			return nil, fmt.Errorf("read config: %w", err)
		}

		if err = yaml.Unmarshal(data, &cfg); err != nil {
			return nil, fmt.Errorf("parse config %s: %w", path, err)
		}
	}

	if err := env.Parse(&cfg); err != nil {
		return nil, fmt.Errorf("read config from environment: %w", err)
	}

	if err := validate.Struct(&cfg); err != nil {
		return nil, fmt.Errorf("invalid config: %w", err)
	}

	return &cfg, nil
}
