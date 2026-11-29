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
	fieldCustomerID = "customerId"
	fieldCreatedAt  = "createdAt"
	fieldStatus     = "status"
	// fieldChargeStartedAt is there once the acquirer was, or is being, asked for the money.
	fieldChargeStartedAt = "chargeStartedAt"
	fieldDeclineReason   = "declineReason"
)

// notThere matches a field the payment does not have.
var notThere = bson.M{"$exists": false}

type Repository struct {
	collection *mongo.Collection
}

func New(lc fx.Lifecycle, db *mongo.Database) *Repository {
	r := &Repository{collection: db.Collection("payments")}

	lc.Append(fx.StartHook(func(ctx context.Context) error {
		// For the pages: a merchant's payments, and a customer's, newest first.
		_, err := r.collection.Indexes().CreateMany(ctx, []mongo.IndexModel{
			{Keys: bson.D{{Key: fieldMerchantID, Value: 1}, {Key: fieldCreatedAt, Value: -1}, {Key: fieldID, Value: -1}}},
			{Keys: bson.D{{Key: fieldCustomerID, Value: 1}, {Key: fieldCreatedAt, Value: -1}, {Key: fieldID, Value: -1}}},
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

// Get returns the merchant's payment.
func (r *Repository) Get(ctx context.Context, merchantID, id string) (*domain.Payment, error) {
	return r.get(ctx, bson.M{fieldMerchantID: merchantID}, id)
}

// GetOfCustomer returns a payment charged, or being charged, to the customer.
func (r *Repository) GetOfCustomer(ctx context.Context, customerID, id string) (*domain.Payment, error) {
	return r.get(ctx, bson.M{fieldCustomerID: customerID}, id)
}

// Move takes a payment from one status to another, with the reason when it is declined, and
// leaves it as it is when it is not in the first status: of two decisions made at the same
// time, the first one stays.
func (r *Repository) Move(ctx context.Context, id string, from, to domain.PaymentStatus, reason domain.DeclineReason) error {
	fields := bson.M{fieldStatus: to}
	if reason != "" {
		fields[fieldDeclineReason] = reason
	}

	if _, err := r.set(ctx, bson.M{fieldID: id, fieldStatus: from}, fields); err != nil {
		return fmt.Errorf("move payment to %s: %w", to, err)
	}

	return nil
}

// StartCharge marks a payment that waits, in the status `from`, as being charged to the
// customer, whose name the merchant sees from now on, and reports false when it cannot: the
// payment is decided, or a call that came first charges it.
func (r *Repository) StartCharge(
	ctx context.Context, id string, from domain.PaymentStatus, customerID, customerDisplayName string, at time.Time,
) (bool, error) {
	started, err := r.set(ctx,
		bson.M{fieldID: id, fieldStatus: from, fieldChargeStartedAt: notThere},
		bson.M{fieldCustomerID: customerID, "customerDisplayName": customerDisplayName, fieldChargeStartedAt: at},
	)
	if err != nil {
		return false, fmt.Errorf("start charge of payment: %w", err)
	}

	return started, nil
}

// AwaitConfirmation makes a payment that waits for evidence wait for the confirmation of the
// customer the face says it is, until confirmBy. A payment a call that came first decided or
// charges is left as it is.
func (r *Repository) AwaitConfirmation(ctx context.Context, id, customerID string, confirmBy time.Time) error {
	_, err := r.set(ctx,
		bson.M{fieldID: id, fieldStatus: domain.PaymentStatusAwaitingEvidence, fieldChargeStartedAt: notThere},
		bson.M{fieldStatus: domain.PaymentStatusAwaitingConfirmation, fieldCustomerID: customerID, "confirmBy": confirmBy},
	)
	if err != nil {
		return fmt.Errorf("await confirmation of payment: %w", err)
	}

	return nil
}

// AwaitThreeDS makes a payment whose charge the payer's bank asks 3-D Secure for wait, from
// the status `from`, until the payer passes it, and notes the acquirer's id of the order they
// pass it with. A payment a call that came first moved on is left as it is.
func (r *Repository) AwaitThreeDS(ctx context.Context, id string, from domain.PaymentStatus, orderID string) error {
	_, err := r.set(ctx,
		bson.M{fieldID: id, fieldStatus: from},
		bson.M{fieldStatus: domain.PaymentStatusAwaitingConfirmation, "threeDSOrderId": orderID},
	)
	if err != nil {
		return fmt.Errorf("await 3-D Secure of payment: %w", err)
	}

	return nil
}

// DeclineUnconfirmed declines a payment that waits for the payer's confirmation, and leaves
// it as it is when the payer has approved it: then its charge is under way.
func (r *Repository) DeclineUnconfirmed(ctx context.Context, id string, reason domain.DeclineReason) error {
	_, err := r.set(ctx,
		bson.M{fieldID: id, fieldStatus: domain.PaymentStatusAwaitingConfirmation, fieldChargeStartedAt: notThere},
		bson.M{fieldStatus: domain.PaymentStatusDeclined, fieldDeclineReason: reason},
	)
	if err != nil {
		return fmt.Errorf("decline unconfirmed payment: %w", err)
	}

	return nil
}

// Page returns up to pageSize payments of the merchant, newest first, and the token of the
// next page, empty on the last one. An empty pageToken starts from the newest payment;
// domain.ErrPageTokenBad when the token is not one this merchant was given.
func (r *Repository) Page(ctx context.Context, merchantID string, pageSize int, pageToken string) ([]*domain.Payment, string, error) {
	return r.page(ctx, bson.M{fieldMerchantID: merchantID}, pageSize, pageToken)
}

// PageOfCustomer is Page for the payments charged, or being charged, to the customer.
func (r *Repository) PageOfCustomer(ctx context.Context, customerID string, pageSize int, pageToken string) ([]*domain.Payment, string, error) {
	return r.page(ctx, bson.M{fieldCustomerID: customerID}, pageSize, pageToken)
}

// set changes fields of the payment the filter matches, and reports whether one matched.
func (r *Repository) set(ctx context.Context, filter, fields bson.M) (bool, error) {
	result, err := r.collection.UpdateOne(ctx, filter, bson.M{"$set": fields})
	if err != nil {
		return false, err
	}

	return result.MatchedCount == 1, nil
}

// get returns the payment with the id when the owner, a merchant or a customer, has it.
func (r *Repository) get(ctx context.Context, owner bson.M, id string) (*domain.Payment, error) {
	var payment domain.Payment

	err := r.collection.FindOne(ctx, bson.M{"$and": bson.A{owner, bson.M{fieldID: id}}}).Decode(&payment)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return nil, domain.ErrPaymentNotFound
	}

	if err != nil {
		return nil, fmt.Errorf("get payment: %w", err)
	}

	return &payment, nil
}

func (r *Repository) page(ctx context.Context, owner bson.M, pageSize int, pageToken string) ([]*domain.Payment, string, error) {
	filter := bson.A{owner}

	// The token is the id of the last payment of the previous page.
	if pageToken != "" {
		after, err := r.get(ctx, owner, pageToken)
		if errors.Is(err, domain.ErrPaymentNotFound) {
			return nil, "", domain.ErrPageTokenBad
		}

		if err != nil {
			return nil, "", err
		}

		// Payments created in the same millisecond are ordered by id.
		filter = append(filter, bson.M{"$or": bson.A{
			bson.M{fieldCreatedAt: bson.M{"$lt": after.CreatedAt}},
			bson.M{fieldCreatedAt: after.CreatedAt, fieldID: bson.M{"$lt": after.ID}},
		}})
	}

	// One more than asked for tells whether there is a next page.
	cursor, err := r.collection.Find(ctx, bson.M{"$and": filter}, options.Find().
		SetSort(bson.D{{Key: fieldCreatedAt, Value: -1}, {Key: fieldID, Value: -1}}).
		SetLimit(int64(pageSize)+1))
	if err != nil {
		return nil, "", fmt.Errorf("list payments: %w", err)
	}

	var payments []*domain.Payment
	if err = cursor.All(ctx, &payments); err != nil {
		return nil, "", fmt.Errorf("list payments: %w", err)
	}

	if len(payments) <= pageSize {
		return payments, "", nil
	}

	return payments[:pageSize], payments[pageSize-1].ID, nil
}
