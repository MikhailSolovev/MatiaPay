// Package payments is the payment flow of the merchant app: the challenge, the decision on the
// evidence, the merchant's list of payments.
package payments

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/attempts"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/devices"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/payments"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/templates"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/appattest"
)

const (
	nonceBytes = 32
	// Time for the payer to show the gesture and for the app to send the evidence.
	evidenceTTL     = 10 * time.Second
	defaultPageSize = 20
	// Payment ids are random: on a clash, draw again.
	idAttempts = 3
	// No 0, 1, I and O: the id is read aloud and typed.
	idAlphabet = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
)

var gestures = []domain.Gesture{
	domain.GestureThumbUp, domain.GestureVictory, domain.GestureOpenPalm, domain.GesturePointingUp,
}

type Service struct {
	logger     *slog.Logger
	thresholds config.Decision
	payments   *payments.Repository
	devices    *devices.Repository
	attempts   *attempts.Repository
	templates  *templates.Repository
	verifier   *appattest.Verifier
	face       *face.Client
}

func New(
	logger *slog.Logger,
	cfg *config.AppConfig,
	paymentsRepo *payments.Repository,
	devicesRepo *devices.Repository,
	attemptsRepo *attempts.Repository,
	templatesRepo *templates.Repository,
	verifier *appattest.Verifier,
	faceClient *face.Client,
) *Service {
	return &Service{
		logger:     logger,
		thresholds: cfg.Decision,
		payments:   paymentsRepo,
		devices:    devicesRepo,
		attempts:   attemptsRepo,
		templates:  templatesRepo,
		verifier:   verifier,
		face:       faceClient,
	}
}

// Start creates a payment and draws the gesture the payer must show.
func (s *Service) Start(ctx context.Context, merchantID string, amount domain.Money) (*domain.Payment, error) {
	// MongoDB keeps milliseconds: cut now, so the payment reads back as it was returned.
	now := time.Now().UTC().Truncate(time.Millisecond)

	random := make([]byte, nonceBytes+1)
	_, _ = rand.Read(random) // never fails

	payment := &domain.Payment{
		MerchantID: merchantID,
		Amount:     amount,
		Status:     domain.PaymentStatusAwaitingEvidence,
		// The server draws the gesture, so the phone cannot prepare an answer (product decision 0002).
		Gesture:   gestures[int(random[nonceBytes])%len(gestures)],
		Nonce:     random[:nonceBytes],
		ExpiresAt: now.Add(evidenceTTL),
		CreatedAt: now,
	}

	var err error
	for range idAttempts {
		payment.ID = newPaymentID()

		if err = s.payments.Insert(ctx, payment); !errors.Is(err, domain.ErrPaymentExists) {
			break
		}
	}

	if err != nil {
		return nil, err
	}

	return payment, nil
}

// SubmitEvidence decides the payment on the evidence. A payment already decided is returned as it is.
func (s *Service) SubmitEvidence(ctx context.Context, merchantID, paymentID string, evidence *domain.Evidence) (*domain.Payment, error) {
	payment, err := s.payments.Get(ctx, merchantID, paymentID)
	if err != nil {
		return nil, err
	}

	if payment.Status != domain.PaymentStatusAwaitingEvidence {
		return payment, nil
	}

	attempt := &domain.Attempt{
		PaymentID:    payment.ID,
		MerchantID:   merchantID,
		KeyID:        evidence.KeyID,
		Amount:       payment.Amount,
		GestureAsked: payment.Gesture,
		GestureSeen:  evidence.Gesture,
		GestureScore: evidence.GestureScore,
		Outcome:      domain.OutcomeDecline,
		CreatedAt:    time.Now(),
	}

	if attempt.FailedCheck, err = s.check(ctx, payment, evidence, attempt); err != nil {
		return nil, err
	}

	if attempt.FailedCheck == "" {
		attempt.Outcome = decide(s.thresholds, attempt.Candidates, payment.Amount.AmountMinor)
		if attempt.Outcome == domain.OutcomeDecline {
			attempt.FailedCheck = domain.CheckMatch
		}
	}

	if err = s.attempts.Insert(ctx, attempt); err != nil {
		return nil, err
	}

	if attempt.Outcome != domain.OutcomeDecline {
		// The payer is recognised. Charging the card, and asking the payer to confirm on a
		// step-up, come with the acquirer (tech 0015); until then the payment stays as it is.
		return nil, domain.ErrAcquirerMissing
	}

	// The merchant's phone learns only "not recognised", never which check failed.
	reason := domain.DeclineReasonNotRecognised
	if attempt.FailedCheck == domain.CheckExpiry {
		reason = domain.DeclineReasonExpired
	}

	if err = s.payments.Decline(ctx, payment.ID, reason); err != nil {
		return nil, err
	}

	return s.payments.Get(ctx, merchantID, paymentID)
}

func (s *Service) Get(ctx context.Context, merchantID, paymentID string) (*domain.Payment, error) {
	return s.payments.Get(ctx, merchantID, paymentID)
}

// List returns a page of the merchant's payments, newest first, and the token of the next
// page, empty on the last one. A pageSize of 0 picks the default.
func (s *Service) List(ctx context.Context, merchantID string, pageSize int, pageToken string) ([]*domain.Payment, string, error) {
	if pageSize == 0 {
		pageSize = defaultPageSize
	}

	// The token is the id of the last payment of the previous page.
	var after *domain.Payment

	if pageToken != "" {
		var err error

		after, err = s.payments.Get(ctx, merchantID, pageToken)
		if errors.Is(err, domain.ErrPaymentNotFound) {
			return nil, "", domain.ErrPageTokenBad
		}

		if err != nil {
			return nil, "", err
		}
	}

	// One more than asked for tells whether there is a next page.
	page, err := s.payments.List(ctx, merchantID, after, pageSize+1)
	if err != nil {
		return nil, "", err
	}

	if len(page) <= pageSize {
		return page, "", nil
	}

	return page[:pageSize], page[pageSize-1].ID, nil
}

// Refund gives the whole amount back. A payment already refunded is returned as it is.
func (s *Service) Refund(ctx context.Context, merchantID, paymentID string) (*domain.Payment, error) {
	payment, err := s.payments.Get(ctx, merchantID, paymentID)
	if err != nil {
		return nil, err
	}

	switch payment.Status {
	case domain.PaymentStatusRefunded:
		return payment, nil
	case domain.PaymentStatusPaid:
		return nil, domain.ErrAcquirerMissing
	case domain.PaymentStatusAwaitingEvidence, domain.PaymentStatusAwaitingConfirmation, domain.PaymentStatusDeclined:
		return nil, domain.ErrNotRefundable
	}

	return nil, fmt.Errorf("payment %s: unknown status %q", payment.ID, payment.Status)
}

// check runs the checks that come before the match, in the order of the decision flow,
// and names the first one that failed, "" when all passed. It fills the attempt on the way.
func (s *Service) check(ctx context.Context, payment *domain.Payment, evidence *domain.Evidence, attempt *domain.Attempt) (domain.Check, error) {
	if !time.Now().Before(payment.ExpiresAt) {
		return domain.CheckExpiry, nil
	}

	genuine, err := s.fromRegisteredDevice(ctx, payment, evidence)
	if err != nil || !genuine {
		return domain.CheckDevice, err
	}

	if evidence.Gesture != payment.Gesture {
		return domain.CheckGesture, nil
	}

	// The app sends the depth map with its best face frame; the other frames are not used yet.
	var best *domain.Frame

	for i := range evidence.Frames {
		if evidence.Frames[i].Depth != nil {
			best = &evidence.Frames[i]

			break
		}
	}

	if best == nil {
		return domain.CheckDepth, nil
	}

	analysis, err := s.face.Analyze(ctx, *best)
	if err != nil {
		return "", err
	}

	attempt.EmbeddingModel, attempt.LivenessModel = analysis.EmbeddingModel, analysis.LivenessModel

	// Nobody, or more than one person: we cannot tell who pays.
	if len(analysis.Faces) != 1 {
		return domain.CheckFace, nil
	}

	face := analysis.Faces[0]
	attempt.LivenessScore, attempt.DepthScore = face.LivenessScore, face.DepthScore

	if face.LivenessScore == nil || *face.LivenessScore < s.thresholds.MinLiveness {
		return domain.CheckLiveness, nil
	}

	if face.DepthScore == nil || *face.DepthScore < s.thresholds.MinDepth {
		return domain.CheckDepth, nil
	}

	attempt.Candidates, err = s.templates.Search(ctx, face.Embedding, analysis.EmbeddingModel)

	return "", err
}

// fromRegisteredDevice tells whether the evidence is signed, for this payment, by a device of
// the merchant, with an assertion that was not used before.
func (s *Service) fromRegisteredDevice(ctx context.Context, payment *domain.Payment, evidence *domain.Evidence) (bool, error) {
	device, err := s.devices.Get(ctx, payment.MerchantID, evidence.KeyID)
	if errors.Is(err, domain.ErrDeviceNotFound) {
		return false, nil
	}

	if err != nil {
		return false, err
	}

	// The app signs clientDataHash = SHA-256(nonce || evidence).
	clientDataHash := sha256.Sum256(append(append([]byte{}, payment.Nonce...), evidence.Raw...))

	counter, err := s.verifier.Assertion(evidence.Assertion, device.PublicKey, clientDataHash[:])
	if err != nil {
		s.logger.InfoContext(ctx, "payment evidence assertion refused", "payment", payment.ID, "error", err)

		return false, nil
	}

	return s.devices.AdvanceCounter(ctx, device.KeyID, int64(counter))
}

// newPaymentID returns an id like "MP-7Q4K-2291".
func newPaymentID() string {
	random := make([]byte, 6)
	_, _ = rand.Read(random) // never fails

	letters := random[:4]
	for i, b := range letters {
		letters[i] = idAlphabet[int(b)%len(idAlphabet)]
	}

	return fmt.Sprintf("MP-%s-%04d", letters, binary.BigEndian.Uint16(random[4:])%10000)
}
