// Package challenges stores the one-time challenges of device registration in MongoDB.
package challenges

import (
	"context"
	"errors"
	"fmt"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.mongodb.org/mongo-driver/v2/mongo/options"
	"go.uber.org/fx"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

type Repository struct {
	collection *mongo.Collection
}

func New(lc fx.Lifecycle, db *mongo.Database) *Repository {
	r := &Repository{collection: db.Collection("device_challenges")}

	lc.Append(fx.StartHook(func(ctx context.Context) error {
		// MongoDB deletes a challenge once expiresAt has passed (tech 0006).
		_, err := r.collection.Indexes().CreateOne(ctx, mongo.IndexModel{
			Keys:    bson.D{{Key: "expiresAt", Value: 1}},
			Options: options.Index().SetExpireAfterSeconds(0),
		})
		if err != nil {
			return fmt.Errorf("device_challenges index: %w", err)
		}

		return nil
	}))

	return r
}

func (r *Repository) Insert(ctx context.Context, challenge *domain.DeviceChallenge) error {
	if _, err := r.collection.InsertOne(ctx, challenge); err != nil {
		return fmt.Errorf("insert challenge: %w", err)
	}

	return nil
}

// Consume deletes the merchant's challenge, so it works once.
func (r *Repository) Consume(ctx context.Context, merchantID string, challenge []byte) error {
	err := r.collection.FindOneAndDelete(ctx, bson.M{
		"_id":        challenge,
		"merchantId": merchantID,
		// MongoDB deletes expired documents about once a minute, not at once.
		"expiresAt": bson.M{"$gt": time.Now()},
	}).Err()
	if errors.Is(err, mongo.ErrNoDocuments) {
		return domain.ErrChallengeUnknown
	}

	if err != nil {
		return fmt.Errorf("consume challenge: %w", err)
	}

	return nil
}
