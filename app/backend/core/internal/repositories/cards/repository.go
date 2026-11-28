// Package cards reads the customers' linked cards from MongoDB.
package cards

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

// New returns the repository of the `cards` collection: `userId`, the acquirer's `bindingId`
// of the card, and `status`. Nothing fills it yet: linking a card in the customer app will.
// We never hold the card number, only the acquirer's token for it.
func New(db *mongo.Database) *Repository {
	return &Repository{collection: db.Collection("cards")}
}

// ActiveBindingID returns the acquirer's token of the customer's active card.
func (r *Repository) ActiveBindingID(ctx context.Context, userID string) (string, error) {
	id, err := bson.ObjectIDFromHex(userID)
	if err != nil {
		return "", fmt.Errorf("card of customer %q: %w", userID, err)
	}

	var card struct {
		BindingID string `bson:"bindingId"`
	}

	err = r.collection.FindOne(ctx, bson.M{"userId": id, "status": "active"}).Decode(&card)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return "", domain.ErrCardNotFound
	}

	if err != nil {
		return "", fmt.Errorf("card of customer %s: %w", userID, err)
	}

	return card.BindingID, nil
}
