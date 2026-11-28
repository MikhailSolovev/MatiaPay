// Package payments stores payments in MongoDB.
package payments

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

// Fields of a payment document the queries use, named as in domain.Payment.
const (
	fieldID         = "_id"
	fieldMerchantID = "merchantId"
	fieldCreatedAt  = "createdAt"
	fieldStatus     = "status"
)

type Repository struct {
	collection *mongo.Collection
}

func New(lc fx.Lifecycle, db *mongo.Database) *Repository {
	r := &Repository{collection: db.Collection("payments")}

	lc.Append(fx.StartHook(func(ctx context.Context) error {
		// For List: a merchant's payments, newest first.
		_, err := r.collection.Indexes().CreateOne(ctx, mongo.IndexModel{
			Keys: bson.D{{Key: fieldMerchantID, Value: 1}, {Key: fieldCreatedAt, Value: -1}, {Key: fieldID, Value: -1}},
		})
		if err != nil {
			return fmt.Errorf("payments index: %w", err)
		}

		return nil
	}))

	return r
}

func (r *Repository) Insert(ctx context.Context, payment *domain.Payment) error {
	_, err := r.collection.InsertOne(ctx, payment)
	if mongo.IsDuplicateKeyError(err) {
		return domain.ErrPaymentExists
	}

	if err != nil {
		return fmt.Errorf("insert payment: %w", err)
	}

	return nil
}

func (r *Repository) Get(ctx context.Context, merchantID, id string) (*domain.Payment, error) {
	var payment domain.Payment

	err := r.collection.FindOne(ctx, bson.M{fieldID: id, fieldMerchantID: merchantID}).Decode(&payment)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return nil, domain.ErrPaymentNotFound
	}

	if err != nil {
		return nil, fmt.Errorf("get payment: %w", err)
	}

	return &payment, nil
}

// Move takes a payment from one status to another, with the reason when it is declined, and
// leaves it as it is when it is not in the first status: of two decisions made at the same
// time, the first one stays.
func (r *Repository) Move(ctx context.Context, id string, from, to domain.PaymentStatus, reason domain.DeclineReason) error {
	set := bson.M{fieldStatus: to}
	if reason != "" {
		set["declineReason"] = reason
	}

	_, err := r.collection.UpdateOne(ctx, bson.M{fieldID: id, fieldStatus: from}, bson.M{"$set": set})
	if err != nil {
		return fmt.Errorf("move payment to %s: %w", to, err)
	}

	return nil
}

// StartCharge marks a payment that waits for evidence as being charged to the customer, and
// reports false when it cannot: the payment is decided, or a call that came first charges it.
func (r *Repository) StartCharge(ctx context.Context, id, customerID string, at time.Time) (bool, error) {
	result, err := r.collection.UpdateOne(ctx,
		bson.M{fieldID: id, fieldStatus: domain.PaymentStatusAwaitingEvidence, "customerId": bson.M{"$exists": false}},
		bson.M{"$set": bson.M{"customerId": customerID, "chargeStartedAt": at}},
	)
	if err != nil {
		return false, fmt.Errorf("start charge of payment: %w", err)
	}

	return result.MatchedCount == 1, nil
}

// List returns up to limit payments of the merchant, newest first, starting right after
// the payment `after`; nil starts from the newest.
func (r *Repository) List(ctx context.Context, merchantID string, after *domain.Payment, limit int) ([]*domain.Payment, error) {
	filter := bson.M{fieldMerchantID: merchantID}
	if after != nil {
		// Payments created in the same millisecond are ordered by id.
		filter["$or"] = bson.A{
			bson.M{fieldCreatedAt: bson.M{"$lt": after.CreatedAt}},
			bson.M{fieldCreatedAt: after.CreatedAt, fieldID: bson.M{"$lt": after.ID}},
		}
	}

	cursor, err := r.collection.Find(ctx, filter, options.Find().
		SetSort(bson.D{{Key: fieldCreatedAt, Value: -1}, {Key: fieldID, Value: -1}}).
		SetLimit(int64(limit)))
	if err != nil {
		return nil, fmt.Errorf("list payments: %w", err)
	}

	var payments []*domain.Payment
	if err = cursor.All(ctx, &payments); err != nil {
		return nil, fmt.Errorf("list payments: %w", err)
	}

	return payments, nil
}
