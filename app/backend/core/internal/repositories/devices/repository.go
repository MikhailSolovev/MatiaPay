// Package devices stores the registered merchant devices in MongoDB.
package devices

import (
	"context"
	"errors"
	"fmt"

	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

type Repository struct {
	collection *mongo.Collection
}

func New(db *mongo.Database) *Repository {
	return &Repository{collection: db.Collection("merchant_devices")}
}

func (r *Repository) Insert(ctx context.Context, device *domain.Device) error {
	_, err := r.collection.InsertOne(ctx, device)
	if mongo.IsDuplicateKeyError(err) {
		return domain.ErrDeviceExists
	}

	if err != nil {
		return fmt.Errorf("insert device: %w", err)
	}

	return nil
}

func (r *Repository) Get(ctx context.Context, merchantID, keyID string) (*domain.Device, error) {
	var device domain.Device

	err := r.collection.FindOne(ctx, bson.M{"_id": keyID, "merchantId": merchantID}).Decode(&device)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return nil, domain.ErrDeviceNotFound
	}

	if err != nil {
		return nil, fmt.Errorf("get device: %w", err)
	}

	return &device, nil
}

// AdvanceCounter stores the counter of an assertion and reports false when it is not above
// the stored one: that assertion was already used.
func (r *Repository) AdvanceCounter(ctx context.Context, keyID string, counter int64) (bool, error) {
	result, err := r.collection.UpdateOne(ctx,
		bson.M{"_id": keyID, "counter": bson.M{"$lt": counter}},
		bson.M{"$set": bson.M{"counter": counter}},
	)
	if err != nil {
		return false, fmt.Errorf("advance device counter: %w", err)
	}

	return result.MatchedCount == 1, nil
}
