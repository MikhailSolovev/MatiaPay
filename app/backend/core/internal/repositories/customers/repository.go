// Package customers stores the customers' accounts in MongoDB: consent, how far enrolment
// got, and what the ID document left behind.
package customers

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

// Fields of a customer document the updates use, named as in domain.Customer.
const (
	fieldConsent     = "consent"
	fieldDisplayName = "displayName"
	fieldIDDocument  = "idDocument"
	fieldFace        = "face"
	fieldIDPhoto     = "idPhoto"
	// fieldIDKey stands for the number of the customer's ID document: an HMAC, never the number.
	fieldIDKey     = "idKey"
	fieldPushToken = "pushToken"
)

type Repository struct {
	collection *mongo.Collection
}

func New(lc fx.Lifecycle, db *mongo.Database) *Repository {
	r := &Repository{collection: db.Collection("customers")}

	lc.Append(fx.StartHook(func(ctx context.Context) error {
		// One ID document is one account (product decision 0003).
		_, err := r.collection.Indexes().CreateOne(ctx, mongo.IndexModel{
			Keys:    bson.D{{Key: fieldIDKey, Value: 1}},
			Options: options.Index().SetUnique(true).SetSparse(true),
		})
		if err != nil {
			return fmt.Errorf("customers index: %w", err)
		}

		return nil
	}))

	return r
}

// Get returns the customer. One we never heard from has started nothing: an empty customer.
func (r *Repository) Get(ctx context.Context, customerID string) (*domain.Customer, error) {
	id, err := bson.ObjectIDFromHex(customerID)
	if err != nil {
		return nil, fmt.Errorf("customer %q: %w", customerID, err)
	}

	var customer domain.Customer

	err = r.collection.FindOne(ctx, bson.M{"_id": id}).Decode(&customer)
	if err != nil && !errors.Is(err, mongo.ErrNoDocuments) {
		return nil, fmt.Errorf("get customer: %w", err)
	}

	return &customer, nil
}

func (r *Repository) SetConsent(ctx context.Context, customerID string, consent *domain.Consent) error {
	return r.set(ctx, customerID, bson.M{fieldConsent: consent})
}

// SetPushToken stores the APNs token of the customer's phone, in place of an earlier one.
func (r *Repository) SetPushToken(ctx context.Context, customerID, token string) error {
	return r.set(ctx, customerID, bson.M{fieldPushToken: token})
}

// AcceptIDDocument notes the customer's ID document: its key, the holder's name and the face
// on its photo. domain.ErrIDDocumentTaken when another account has a document with this key.
func (r *Repository) AcceptIDDocument(ctx context.Context, customerID, idKey, displayName string, photo *domain.FaceTemplate) error {
	err := r.set(ctx, customerID, bson.M{
		fieldIDKey:       idKey,
		fieldDisplayName: displayName,
		fieldIDPhoto:     photo,
		fieldIDDocument:  domain.StepAccepted,
	})
	if mongo.IsDuplicateKeyError(err) {
		return domain.ErrIDDocumentTaken
	}

	return err
}

func (r *Repository) SetIDDocument(ctx context.Context, customerID string, status domain.StepStatus) error {
	return r.set(ctx, customerID, bson.M{fieldIDDocument: status})
}

func (r *Repository) SetFace(ctx context.Context, customerID string, status domain.StepStatus) error {
	return r.set(ctx, customerID, bson.M{fieldFace: status})
}

// DeleteFaceData forgets the face on the ID photo and takes enrolment back to before the ID
// document: without that photo no selfie can be checked. The document's key stays, so the
// document cannot open a second account.
func (r *Repository) DeleteFaceData(ctx context.Context, customerID string) error {
	return r.update(ctx, customerID, bson.M{"$unset": bson.M{fieldIDPhoto: "", fieldIDDocument: "", fieldFace: ""}})
}

func (r *Repository) set(ctx context.Context, customerID string, fields bson.M) error {
	return r.update(ctx, customerID, bson.M{"$set": fields})
}

// update changes the customer's document, creating it on the customer's first call.
func (r *Repository) update(ctx context.Context, customerID string, update bson.M) error {
	id, err := bson.ObjectIDFromHex(customerID)
	if err != nil {
		return fmt.Errorf("customer %q: %w", customerID, err)
	}

	if _, err = r.collection.UpdateByID(ctx, id, update, options.UpdateOne().SetUpsert(true)); err != nil {
		return fmt.Errorf("update customer: %w", err)
	}

	return nil
}
