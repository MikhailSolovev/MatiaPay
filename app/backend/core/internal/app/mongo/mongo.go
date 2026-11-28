// Package mongo owns the MongoDB connection (tech 0005).
package mongo

import (
	"fmt"

	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.mongodb.org/mongo-driver/v2/mongo/options"
	"go.uber.org/fx"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
)

// New returns the service's database. The driver connects on first use:
// the repositories do that when they create their indexes at start.
func New(lc fx.Lifecycle, cfg *config.AppConfig) (*mongo.Database, error) {
	client, err := mongo.Connect(options.Client().ApplyURI(cfg.Mongo.URI))
	if err != nil {
		return nil, fmt.Errorf("mongo: %w", err)
	}

	lc.Append(fx.StopHook(client.Disconnect))

	return client.Database(cfg.Mongo.Database), nil
}
