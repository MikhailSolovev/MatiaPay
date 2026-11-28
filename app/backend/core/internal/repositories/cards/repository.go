// Package cards stores the customers' linked cards in MongoDB.
package cards

import (
	"context"
	"errors"
	"fmt"

	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.mongodb.org/mongo-driver/v2/mongo/options"
	"go.uber.org/fx"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

// Fields of a card document the queries use, named as in domain.Card.
const (
	fieldUserID = "userId"
	fieldStatus = "status"
)

type Repository struct {
	collection *mongo.Collection
}

// New returns the repository of the `cards` collection: `userId` and the card as domain.Card.
// We never hold the card number, only the acquirer's token for it.
func New(lc fx.Lifecycle, db *mongo.Database) *Repository {
	r := &Repository{collection: db.Collection("cards")}

	lc.Append(fx.StartHook(func(ctx context.Context) error {
		// A customer has one card: the one face payments are charged to.
		_, err := r.collection.Indexes().CreateOne(ctx, mongo.IndexModel{
			Keys:    bson.D{{Key: fieldUserID, Value: 1}},
			Options: options.Index().SetUnique(true),
		})
		if err != nil {
			return fmt.Errorf("cards index: %w", err)
		}

		return nil
	}))

	return r
}

// Get returns the customer's card, linked or still being linked.
func (r *Repository) Get(ctx context.Context, userID string) (*domain.Card, error) {
	id, err := bson.ObjectIDFromHex(userID)
	if err != nil {
		return nil, fmt.Errorf("card of customer %q: %w", userID, err)
	}

	var card domain.Card

	err = r.collection.FindOne(ctx, bson.M{fieldUserID: id}).Decode(&card)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return nil, domain.ErrCardNotFound
	}

	if err != nil {
		return nil, fmt.Errorf("card of customer %s: %w", userID, err)
	}

	return &card, nil
}

// ActiveBindingID returns the acquirer's token of the customer's active card.
func (r *Repository) ActiveBindingID(ctx context.Context, userID string) (string, error) {
	card, err := r.Get(ctx, userID)
	if err != nil {
		return "", err
	}

	if card.Status != domain.CardActive {
		return "", domain.ErrCardNotFound
	}

	return card.BindingID, nil
}

// StartLink notes the acquirer's order the customer links a card with, in place of an order
// they started before and never finished. domain.ErrCardExists when a card is linked already.
func (r *Repository) StartLink(ctx context.Context, userID, linkOrder string) error {
	id, err := bson.ObjectIDFromHex(userID)
	if err != nil {
		return fmt.Errorf("card of customer %q: %w", userID, err)
	}

	// An active card does not match, so the upsert tries to insert a second card of the
	// customer, which the unique index refuses.
	_, err = r.collection.UpdateOne(ctx,
		bson.M{fieldUserID: id, fieldStatus: bson.M{"$ne": domain.CardActive}},
		bson.M{"$set": domain.Card{Status: domain.CardPending, LinkOrder: linkOrder}},
		options.UpdateOne().SetUpsert(true),
	)
	if mongo.IsDuplicateKeyError(err) {
		return domain.ErrCardExists
	}

	if err != nil {
		return fmt.Errorf("start card link: %w", err)
	}

	return nil
}

// Activate turns the card being linked into the customer's card, as the acquirer stored it.
func (r *Repository) Activate(ctx context.Context, userID string, card *domain.Card) error {
	id, err := bson.ObjectIDFromHex(userID)
	if err != nil {
		return fmt.Errorf("card of customer %q: %w", userID, err)
	}

	// Only the order the card came from: a newer one may have replaced it meanwhile.
	_, err = r.collection.UpdateOne(ctx,
		bson.M{fieldUserID: id, fieldStatus: domain.CardPending, "linkOrder": card.LinkOrder},
		bson.M{"$set": card},
	)
	if err != nil {
		return fmt.Errorf("activate card: %w", err)
	}

	return nil
}

func (r *Repository) Delete(ctx context.Context, userID string) error {
	id, err := bson.ObjectIDFromHex(userID)
	if err != nil {
		return fmt.Errorf("card of customer %q: %w", userID, err)
	}

	if _, err = r.collection.DeleteOne(ctx, bson.M{fieldUserID: id}); err != nil {
		return fmt.Errorf("delete card: %w", err)
	}

	return nil
}
