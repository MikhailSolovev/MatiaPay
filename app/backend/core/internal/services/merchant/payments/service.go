// Package payments is the payment flow of the merchant app: the challenge, the decision on the
// evidence, the merchant's list of payments.
package payments

import (
	"context"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"fmt"
	"time"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/attempts"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/cards"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/payments"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/templates"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/charge"
)

const (
	// Time for the payer to show the gesture and for the app to send the evidence.
	evidenceTTL     = 10 * time.Second
	defaultPageSize = 20
	// Time for the payer to take their phone and confirm a payment the face alone is not enough for.
	confirmationTTL = 2 * time.Minute
	// Payment ids are random: on a clash, draw again.
	idAttempts = 3
	// No 0, 1, I and O: the id is read aloud and typed.
	idAlphabet = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
)

var gestures = []domain.Gesture{
	domain.GestureThumbUp, domain.GestureVictory, domain.GestureOpenPalm, domain.GesturePointingUp,
}

type Service struct {
	thresholds config.Decision
	payments   *payments.Repository
	attempts   *attempts.Repository
	templates  *templates.Repository
	cards      *cards.Repository
	face       *face.Client
	acquirer   *jcc.Client
	charges    *charge.Service
}

func New(
	cfg *config.AppConfig,
	paymentsRepo *payments.Repository,
	attemptsRepo *attempts.Repository,
	templatesRepo *templates.Repository,
	cardsRepo *cards.Repository,
	faceClient *face.Client,
	acquirer *jcc.Client,
	charges *charge.Service,
) *Service {
	return &Service{
		thresholds: cfg.Decision,
		payments:   paymentsRepo,
		attempts:   attemptsRepo,
		templates:  templatesRepo,
		cards:      cardsRepo,
		face:       faceClient,
		acquirer:   acquirer,
		charges:    charges,
	}
}

// Start creates a payment and draws the gesture the payer must show.
func (s *Service) Start(ctx context.Context, merchantID string, amount domain.Money) (*domain.Payment, error) {
	if amount.Currency != domain.CurrencyEUR {
		return nil, domain.ErrCurrencyUnsupported
	}

	// MongoDB keeps milliseconds: cut now, so the payment reads back as it was returned.
	now := time.Now().UTC().Truncate(time.Millisecond)

	random := make([]byte, 1)
	_, _ = rand.Read(random) // never fails

	payment := &domain.Payment{
		MerchantID: merchantID,
		Amount:     amount,
		Status:     domain.PaymentStatusAwaitingEvidence,
		// The server draws the gesture, so the phone cannot prepare an answer (product decision 0002).
		Gesture:   gestures[int(random[0])%len(gestures)],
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

	// An earlier call started the charge and never learned how it went. The evidence does not
	// matter any more: only the acquirer knows whether the card was charged.
	if payment.ChargeInFlight() {
		return s.charges.Settle(ctx, payment)
	}

	attempt := &domain.Attempt{
		PaymentID:    payment.ID,
		MerchantID:   merchantID,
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

	// The card of the customer the face says it is, when the payment may go on.
	var bindingID string

	if attempt.FailedCheck == "" {
		attempt.Outcome = decide(s.thresholds, attempt.Candidates, payment.Amount.AmountMinor)

		switch attempt.Outcome {
		case domain.OutcomeDecline:
			attempt.FailedCheck = domain.CheckMatch
		case domain.OutcomeApprove, domain.OutcomeStepUp:
			bindingID, err = s.cards.ActiveBindingID(ctx, attempt.Candidates[0].UserID)
			if errors.Is(err, domain.ErrCardNotFound) {
				attempt.FailedCheck, err = domain.CheckCard, nil
			}

			if err != nil {
				return nil, err
			}
		}
	}

	if err = s.attempts.Insert(ctx, attempt); err != nil {
		return nil, err
	}

	if bindingID != "" {
		customerID := attempt.Candidates[0].UserID

		if attempt.Outcome == domain.OutcomeApprove {
			return s.charges.Start(ctx, payment, customerID, bindingID)
		}

		// Probably them, not surely, or the amount is large: the payment waits until they
		// confirm it on their own phone (product decision 0007). Nothing is charged before.
		err = s.payments.AwaitConfirmation(ctx, payment.ID, customerID, time.Now().Add(confirmationTTL))
		if err != nil {
			return nil, err
		}

		return s.payments.Get(ctx, merchantID, paymentID)
	}

	// The merchant's phone learns only this much, never which check failed.
	reason := domain.DeclineReasonNotRecognised

	switch attempt.FailedCheck {
	case domain.CheckExpiry:
		reason = domain.DeclineReasonExpired
	case domain.CheckCard:
		reason = domain.DeclineReasonCardDeclined
	case domain.CheckGesture, domain.CheckFace, domain.CheckLiveness, domain.CheckDepth, domain.CheckMatch:
	}

	return s.charges.Decline(ctx, payment, reason)
}

// Get returns the merchant's payment, where it stands now: the app polls it while a charge is
// under way or the payer confirms on their phone, and so gets to the end.
func (s *Service) Get(ctx context.Context, merchantID, paymentID string) (*domain.Payment, error) {
	payment, err := s.payments.Get(ctx, merchantID, paymentID)
	if err != nil {
		return nil, err
	}

	return s.charges.Refresh(ctx, payment)
}

// List returns a page of the merchant's payments, newest first, and the token of the next
// page, empty on the last one. A pageSize of 0 picks the default.
func (s *Service) List(ctx context.Context, merchantID string, pageSize int, pageToken string) ([]*domain.Payment, string, error) {
	if pageSize == 0 {
		pageSize = defaultPageSize
	}

	return s.payments.Page(ctx, merchantID, pageSize, pageToken)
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
		if err = s.acquirer.Refund(ctx, payment.ID, payment.Amount); err != nil {
			return nil, err
		}

		// A refund we fail to note here is asked for again, and the acquirer refunds an order once.
		err = s.payments.Move(ctx, payment.ID, domain.PaymentStatusPaid, domain.PaymentStatusRefunded, "")
		if err != nil {
			return nil, err
		}

		return s.payments.Get(ctx, merchantID, paymentID)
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
