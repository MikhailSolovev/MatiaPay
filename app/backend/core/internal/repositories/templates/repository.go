// Package templates stores the face templates of enrolled customers in MongoDB and searches them.
package templates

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

const (
	collectionName = "face_templates"
	// VectorIndex is the vector search index on face_templates: `embedding` as a cosine
	// vector, `model` and `status` as filters.
	VectorIndex = "face_vector"
	// The size of an embedding of the face service's model (ArcFace).
	embeddingSize = 512
	// The search looks at this many nearest templates before it keeps the best ones.
	numCandidates = 200
	// The only status a template is stored with; a search asks for it.
	statusActive = "active"
	// MongoDB's code for "the collection is there already".
	namespaceExists = 48
	// How often the start asks whether MongoDB has built the vector index.
	indexPollInterval = 100 * time.Millisecond

	// Fields of a template document.
	fieldUserID    = "userId"
	fieldEmbedding = "embedding"
	fieldModel     = "model"
	fieldStatus    = "status"
)

// indexField is a field of a vector search index, in MongoDB's words.
type indexField struct {
	Type          string `bson:"type"`
	Path          string `bson:"path"`
	NumDimensions int    `bson:"numDimensions,omitempty"`
	Similarity    string `bson:"similarity,omitempty"`
}

type Repository struct {
	collection *mongo.Collection
}

func New(lc fx.Lifecycle, db *mongo.Database) *Repository {
	r := &Repository{collection: db.Collection(collectionName)}

	lc.Append(fx.StartHook(func(ctx context.Context) error {
		if err := r.ensureVectorIndex(ctx, db); err != nil {
			return fmt.Errorf("face_templates vector index: %w", err)
		}

		return nil
	}))

	return r
}

// Put stores the customer's face template, in place of the one of the same model.
func (r *Repository) Put(ctx context.Context, userID string, template *domain.FaceTemplate) error {
	id, err := bson.ObjectIDFromHex(userID)
	if err != nil {
		return fmt.Errorf("face template of customer %q: %w", userID, err)
	}

	_, err = r.collection.ReplaceOne(ctx,
		bson.M{fieldUserID: id, fieldModel: template.Model},
		bson.M{
			fieldUserID: id, fieldEmbedding: template.Embedding, fieldModel: template.Model,
			fieldStatus: statusActive, "createdAt": time.Now(),
		},
		options.Replace().SetUpsert(true),
	)
	if err != nil {
		return fmt.Errorf("put face template: %w", err)
	}

	return nil
}

// Delete removes every face template of the customer.
func (r *Repository) Delete(ctx context.Context, userID string) error {
	id, err := bson.ObjectIDFromHex(userID)
	if err != nil {
		return fmt.Errorf("face template of customer %q: %w", userID, err)
	}

	if _, err = r.collection.DeleteMany(ctx, bson.M{fieldUserID: id}); err != nil {
		return fmt.Errorf("delete face templates: %w", err)
	}

	return nil
}

// Search returns the two active templates of the model closest to the embedding, best first:
// the decision needs the gap between the best and the runner-up.
func (r *Repository) Search(ctx context.Context, embedding []float32, model string) ([]domain.Candidate, error) {
	cursor, err := r.collection.Aggregate(ctx, bson.A{
		bson.M{"$vectorSearch": bson.M{
			"index":         VectorIndex,
			"path":          fieldEmbedding,
			"queryVector":   embedding,
			"numCandidates": numCandidates,
			"limit":         2,
			// Templates of different models are not comparable.
			"filter": bson.M{fieldModel: model, fieldStatus: statusActive},
		}},
		bson.M{"$project": bson.M{fieldUserID: 1, "score": bson.M{"$meta": "vectorSearchScore"}}},
	})
	if err != nil {
		return nil, fmt.Errorf("search face templates: %w", err)
	}

	var found []struct {
		UserID bson.ObjectID `bson:"userId"`
		Score  float64       `bson:"score"`
	}
	if err = cursor.All(ctx, &found); err != nil {
		return nil, fmt.Errorf("search face templates: %w", err)
	}

	candidates := make([]domain.Candidate, len(found))
	for i, template := range found {
		// MongoDB reports cosine similarity as (1 + cosine) / 2; the thresholds are in cosine.
		candidates[i] = domain.Candidate{UserID: template.UserID.Hex(), Score: float32(2*template.Score - 1)}
	}

	return candidates, nil
}

// ensureVectorIndex creates the vector index when it is not there, and returns once MongoDB
// can search it: it builds an index after the call that creates it, and until then a search
// fails. So the service starts only when it can tell faces apart.
func (r *Repository) ensureVectorIndex(ctx context.Context, db *mongo.Database) error {
	created := false

	for {
		indexes, err := r.collection.SearchIndexes().List(ctx, options.SearchIndexes().SetName(VectorIndex))
		if err != nil {
			return err
		}

		var found []struct {
			Queryable bool `bson:"queryable"`
		}
		if err = indexes.All(ctx, &found); err != nil {
			return err
		}

		if len(found) > 0 && found[0].Queryable {
			return nil
		}

		if len(found) == 0 && !created {
			if err = r.createVectorIndex(ctx, db); err != nil {
				return err
			}

			created = true
		}

		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(indexPollInterval):
		}
	}
}

// createVectorIndex makes the index: `embedding` as a cosine vector, with `model` and
// `status` to filter on, because a search asks for the active templates of one model.
func (r *Repository) createVectorIndex(ctx context.Context, db *mongo.Database) error {
	// A search index needs its collection to be there.
	err := db.CreateCollection(ctx, collectionName)
	if failure, failed := errors.AsType[mongo.CommandError](err); err != nil && (!failed || failure.Code != namespaceExists) {
		return err
	}

	fields := []indexField{{Type: "vector", Path: fieldEmbedding, NumDimensions: embeddingSize, Similarity: "cosine"}}
	for _, path := range []string{fieldModel, fieldStatus} {
		fields = append(fields, indexField{Type: "filter", Path: path})
	}

	_, err = r.collection.SearchIndexes().CreateOne(ctx, mongo.SearchIndexModel{
		Definition: bson.M{"fields": fields},
		Options:    options.SearchIndexes().SetName(VectorIndex).SetType("vectorSearch"),
	})

	return err
}
