// Package enrolment takes a customer from consent to a face template: the ID document, then
// the selfie that must be the person on it (product decision 0003).
package enrolment

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/customers"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/templates"
)

type Service struct {
	logger      *slog.Logger
	idKeySecret []byte
	minIDMatch  float32
	thresholds  config.Decision
	customers   *customers.Repository
	templates   *templates.Repository
	face        *face.Client
}

func New(
	logger *slog.Logger,
	cfg *config.AppConfig,
	customersRepo *customers.Repository,
	templatesRepo *templates.Repository,
	faceClient *face.Client,
) *Service {
	return &Service{
		logger:      logger,
		idKeySecret: []byte(cfg.Enrolment.IDKeySecret),
		minIDMatch:  cfg.Enrolment.MinIDMatch,
		thresholds:  cfg.Decision,
		customers:   customersRepo,
		templates:   templatesRepo,
		face:        faceClient,
	}
}

// GiveConsent notes what the customer agreed to. Given again, it replaces the earlier one.
func (s *Service) GiveConsent(ctx context.Context, customerID string, purposes []domain.ConsentPurpose, textVersion string) error {
	return s.customers.SetConsent(ctx, customerID, &domain.Consent{
		Purposes: purposes, TextVersion: textVersion, GivenAt: time.Now(),
	})
}

// SubmitIDDocument checks the customer's ID document: mrz is its machine-readable zone, image
// the page with the photo. Until the face is accepted, a customer may submit a document again.
func (s *Service) SubmitIDDocument(ctx context.Context, customerID, mrz string, image []byte) (domain.StepStatus, error) {
	customer, err := s.customers.Get(ctx, customerID)
	if err != nil {
		return "", err
	}

	if customer.Consent == nil || customer.Face == domain.StepAccepted || customer.Face == domain.StepInReview {
		return "", domain.ErrEnrolmentOrder
	}

	status, err := s.checkIDDocument(ctx, customerID, mrz, image)
	if err != nil || status == domain.StepAccepted {
		return status, err
	}

	return status, s.customers.SetIDDocument(ctx, customerID, status)
}

// SubmitSelfie checks that the frames show the live person of the ID photo, and nobody who
// has an account already. Accepted, their face becomes the template payments are matched to.
func (s *Service) SubmitSelfie(ctx context.Context, customerID string, frames [][]byte) (domain.StepStatus, error) {
	customer, err := s.customers.Get(ctx, customerID)
	if err != nil {
		return "", err
	}

	if customer.IDDocument != domain.StepAccepted || customer.IDPhoto == nil ||
		customer.Face == domain.StepAccepted || customer.Face == domain.StepInReview {
		return "", domain.ErrEnrolmentOrder
	}

	status, err := s.checkSelfie(ctx, customerID, customer.IDPhoto, frames)
	if err != nil {
		return "", err
	}

	return status, s.customers.SetFace(ctx, customerID, status)
}

// checkIDDocument decides on the document and, when it accepts it, notes it on the customer.
func (s *Service) checkIDDocument(ctx context.Context, customerID, mrz string, image []byte) (domain.StepStatus, error) {
	document, err := parseMRZ(mrz)
	if err != nil {
		s.logger.InfoContext(ctx, "ID document rejected", "customer", customerID, "reason", err)

		return domain.StepRejected, nil
	}

	if document.Expired(time.Now()) {
		s.logger.InfoContext(ctx, "ID document rejected", "customer", customerID, "reason", "expired")

		return domain.StepRejected, nil
	}

	analyses, err := s.face.AnalyzeAll(ctx, []domain.Frame{{JPEG: image}}, false)
	if err != nil {
		return "", err
	}

	// A document may print the photo twice, the second one small and faint: take the largest face.
	var photo *domain.Face

	for i, found := range analyses[0].Faces {
		if photo == nil || found.Size > photo.Size {
			photo = &analyses[0].Faces[i]
		}
	}

	if photo == nil {
		s.logger.InfoContext(ctx, "ID document rejected", "customer", customerID, "reason", "no face on the image")

		return domain.StepRejected, nil
	}

	// The key stands for the document in the database. An HMAC, not a plain hash: document
	// numbers are short enough to try them all.
	idKey := hmac.New(sha256.New, s.idKeySecret)
	_, _ = fmt.Fprintf(idKey, "%s|%s|%s", document.Country, document.Type, document.Number) // never fails

	err = s.customers.AcceptIDDocument(ctx, customerID, hex.EncodeToString(idKey.Sum(nil)), document.DisplayName(),
		&domain.FaceTemplate{Embedding: photo.Embedding, Model: analyses[0].EmbeddingModel})
	if errors.Is(err, domain.ErrIDDocumentTaken) {
		s.logger.WarnContext(ctx, "ID document of another account submitted", "customer", customerID)

		return domain.StepInReview, nil
	}

	if err != nil {
		return "", err
	}

	return domain.StepAccepted, nil
}

// checkSelfie decides on the selfie and, when it accepts it, stores the face template.
func (s *Service) checkSelfie(ctx context.Context, customerID string, idPhoto *domain.FaceTemplate, frames [][]byte) (domain.StepStatus, error) {
	selfie := make([]domain.Frame, len(frames))
	for i, frame := range frames {
		selfie[i].JPEG = frame
	}

	analyses, err := s.face.AnalyzeAll(ctx, selfie, true)
	if err != nil {
		return "", err
	}

	model := analyses[0].EmbeddingModel
	if model != idPhoto.Model {
		// shortcut: the model changed between the two steps, which only a deploy in those
		// minutes does. The call fails; handle it when the re-embed job of a model switch exists.
		return "", fmt.Errorf("selfie of customer %s: ID photo embedded by %s, selfie by %s", customerID, idPhoto.Model, model)
	}

	// The frame closest to the ID photo becomes the template: that photo looks straight at
	// the camera, the frames of the head turn do not all.
	var (
		best      []float32
		bestMatch float32 = -1
	)

	for _, analysis := range analyses {
		// Nobody, or more than one person: we cannot tell who enrols.
		if len(analysis.Faces) != 1 {
			s.logger.InfoContext(ctx, "selfie rejected", "customer", customerID, "reason", "not one face in a frame")

			return domain.StepRejected, nil
		}

		found := analysis.Faces[0]
		if found.LivenessScore == nil || *found.LivenessScore < s.thresholds.MinLiveness {
			s.logger.InfoContext(ctx, "selfie rejected", "customer", customerID, "reason", "not live")

			return domain.StepRejected, nil
		}

		if match := cosine(found.Embedding, idPhoto.Embedding); match > bestMatch {
			best, bestMatch = found.Embedding, match
		}
	}

	if bestMatch < s.minIDMatch {
		s.logger.InfoContext(ctx, "selfie rejected", "customer", customerID, "reason", "not the person of the ID photo", "match", bestMatch)

		return domain.StepRejected, nil
	}

	// One face is one account: a face that the till could take for another customer's is a
	// possible second account of that person, whatever document it comes with.
	candidates, err := s.templates.Search(ctx, best, model)
	if err != nil {
		return "", err
	}

	for _, candidate := range candidates {
		if candidate.UserID != customerID && candidate.Score >= s.thresholds.Reject {
			s.logger.WarnContext(ctx, "selfie looks like another customer",
				"customer", customerID, "other", candidate.UserID, "score", candidate.Score)

			return domain.StepInReview, nil
		}
	}

	err = s.templates.Put(ctx, customerID, &domain.FaceTemplate{Embedding: best, Model: model})
	if err != nil {
		return "", err
	}

	return domain.StepAccepted, nil
}

// cosine is the cosine similarity of two L2-normalised embeddings: their dot product.
func cosine(a, b []float32) float32 {
	var sum float32
	for i := range min(len(a), len(b)) {
		sum += a[i] * b[i]
	}

	return sum
}
