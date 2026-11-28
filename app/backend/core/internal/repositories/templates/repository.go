// Package templates searches the face templates of enrolled customers in MongoDB.
package templates

import (
	"context"
	"fmt"

	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

const (
	// VectorIndex is the vector search index on face_templates: `embedding` as a 512-dimension
	// cosine vector, `model` and `status` as filters. Nothing creates it yet: enrolment will.
	VectorIndex = "face_vector"
	// The search looks at this many nearest templates before it keeps the best ones.
	numCandidates = 200
)

type Repository struct {
	collection *mongo.Collection
}

func New(db *mongo.Database) *Repository {
	return &Repository{collection: db.Collection("face_templates")}
}

// Search returns the two active templates of the model closest to the embedding, best first:
// the decision needs the gap between the best and the runner-up.
func (r *Repository) Search(ctx context.Context, embedding []float32, model string) ([]domain.Candidate, error) {
	cursor, err := r.collection.Aggregate(ctx, bson.A{
		bson.M{"$vectorSearch": bson.M{
			"index":         VectorIndex,
			"path":          "embedding",
			"queryVector":   embedding,
			"numCandidates": numCandidates,
			"limit":         2,
			// Templates of different models are not comparable.
			"filter": bson.M{"model": model, "status": "active"},
		}},
		bson.M{"$project": bson.M{"userId": 1, "score": bson.M{"$meta": "vectorSearchScore"}}},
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
