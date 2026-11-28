// Package attempts stores the record of every payment decision in MongoDB (product decision 0004).
package attempts

import (
	"context"
	"fmt"

	"go.mongodb.org/mongo-driver/v2/mongo"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

type Repository struct {
	collection *mongo.Collection
}

func New(db *mongo.Database) *Repository {
	return &Repository{collection: db.Collection("payment_attempts")}
}

func (r *Repository) Insert(ctx context.Context, attempt *domain.Attempt) error {
	if _, err := r.collection.InsertOne(ctx, attempt); err != nil {
		return fmt.Errorf("insert payment attempt: %w", err)
	}

	return nil
}
