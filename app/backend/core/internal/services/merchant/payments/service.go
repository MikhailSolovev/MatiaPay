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
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/attempts"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/cards"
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
	// Longer than a call that started a charge can live. After it, a charge the acquirer
	// never heard of is over: nothing was taken and nothing will be.
	chargeWindow = 2 * time.Minute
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
	cards      *cards.Repository
	verifier   *appattest.Verifier
	face       *face.Client
	acquirer   *jcc.Client
}

func New(
	logger *slog.Logger,
	cfg *config.AppConfig,
	paymentsRepo *payments.Repository,
	devicesRepo *devices.Repository,
	attemptsRepo *attempts.Repository,
	templatesRepo *templates.Repository,
	cardsRepo *cards.Repository,
	verifier *appattest.Verifier,
	faceClient *face.Client,
	acquirer *jcc.Client,
) *Service {
	return &Service{
		logger:     logger,
		thresholds: cfg.Decision,
		payments:   paymentsRepo,
		devices:    devicesRepo,
		attempts:   attemptsRepo,
		templates:  templatesRepo,
		cards:      cardsRepo,
		verifier:   verifier,
		face:       faceClient,
		acquirer:   acquirer,
	}
}

// Start creates a payment and draws the gesture the payer must show.
func (s *Service) Start(ctx context.Context, merchantID string, amount domain.Money) (*domain.Payment, error) {
	if amount.Currency != domain.CurrencyEUR {
		return nil, domain.ErrCurrencyUnsupported
	}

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

	// An earlier call started the charge and never learned how it went. The evidence does not
	// matter any more: only the acquirer knows whether the card was charged.
	if payment.CustomerID != "" {
		return s.settle(ctx, payment)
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

	// The card of the customer the face says it is, when the face alone is enough.
	var bindingID string

	if attempt.FailedCheck == "" {
		attempt.Outcome = decide(s.thresholds, attempt.Candidates, payment.Amount.AmountMinor)

		switch attempt.Outcome {
		case domain.OutcomeDecline:
			attempt.FailedCheck = domain.CheckMatch
		case domain.OutcomeApprove:
			bindingID, err = s.cards.ActiveBindingID(ctx, attempt.Candidates[0].UserID)
			if errors.Is(err, domain.ErrCardNotFound) {
				attempt.FailedCheck, err = domain.CheckCard, nil
			}

			if err != nil {
				return nil, err
			}
		case domain.OutcomeStepUp:
			// The payer would confirm on their own phone. Until the customer app can do that,
			// the payment is declined below and they pay another way (product decision 0006).
		}
	}

	if err = s.attempts.Insert(ctx, attempt); err != nil {
		return nil, err
	}

	if bindingID != "" {
		return s.charge(ctx, payment, attempt.Candidates[0].UserID, bindingID)
	}

	// The merchant's phone learns only this much, never which check failed.
	reason := domain.DeclineReasonNotRecognised

	switch attempt.FailedCheck {
	case domain.CheckExpiry:
		reason = domain.DeclineReasonExpired
	case domain.CheckCard:
		reason = domain.DeclineReasonCardDeclined
	case domain.CheckDevice, domain.CheckGesture, domain.CheckFace, domain.CheckLiveness, domain.CheckDepth, domain.CheckMatch:
	}

	return s.decline(ctx, payment, reason)
}

// Get returns the merchant's payment. A payment whose charge was started and never finished
// is settled with the acquirer first, so the app that polls it gets to the end.
func (s *Service) Get(ctx context.Context, merchantID, paymentID string) (*domain.Payment, error) {
	payment, err := s.payments.Get(ctx, merchantID, paymentID)
	if err != nil {
		return nil, err
	}

	if payment.Status != domain.PaymentStatusAwaitingEvidence || payment.CustomerID == "" {
		return payment, nil
	}

	settled, err := s.settle(ctx, payment)
	if errors.Is(err, domain.ErrChargePending) {
		return payment, nil
	}

	return settled, err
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

// charge takes the amount from the customer's stored card.
func (s *Service) charge(ctx context.Context, payment *domain.Payment, customerID, bindingID string) (*domain.Payment, error) {
	// Mark the payment first. From here on only the acquirer knows whether money moved, and a
	// later call must ask it instead of deciding again: say, declining as expired a payment
	// whose card was charged.
	payment.CustomerID, payment.ChargeStartedAt = customerID, time.Now()

	started, err := s.payments.StartCharge(ctx, payment.ID, customerID, payment.ChargeStartedAt)
	if err != nil {
		return nil, err
	}

	if !started {
		// A call that came first decided the payment or charges it now.
		return s.payments.Get(ctx, payment.MerchantID, payment.ID)
	}

	state, err := s.acquirer.Pay(ctx, domain.Order{
		Number: payment.ID, Amount: payment.Amount, CustomerID: customerID, BindingID: bindingID,
	})
	if err != nil {
		return nil, err
	}

	return s.finish(ctx, payment, state)
}

// settle ends a payment whose charge was started by a call that never learned how it went.
// It only asks the acquirer: the charge of a payment is started once.
func (s *Service) settle(ctx context.Context, payment *domain.Payment) (*domain.Payment, error) {
	state, err := s.acquirer.State(ctx, payment.ID)
	if errors.Is(err, domain.ErrOrderNotFound) {
		if time.Since(payment.ChargeStartedAt) < chargeWindow {
			// The call that started the charge may still be on its way to the acquirer.
			return nil, domain.ErrChargePending
		}

		// It never got there, and now it never will: nothing was taken.
		return s.decline(ctx, payment, domain.DeclineReasonCardDeclined)
	}

	if err != nil {
		return nil, err
	}

	return s.finish(ctx, payment, state)
}

// finish moves a payment to where the acquirer says its charge ended.
func (s *Service) finish(ctx context.Context, payment *domain.Payment, state domain.ChargeState) (*domain.Payment, error) {
	switch state {
	case domain.ChargePaid:
		err := s.payments.Move(ctx, payment.ID, domain.PaymentStatusAwaitingEvidence, domain.PaymentStatusPaid, "")
		if err != nil {
			return nil, err
		}

		return s.payments.Get(ctx, payment.MerchantID, payment.ID)
	case domain.ChargeDeclined, domain.ChargeNeedsConfirmation:
		// 3-D Secure needs the payer's own phone. Until the customer app can do that, the
		// payment is declined and they pay another way (product decision 0006).
		return s.decline(ctx, payment, domain.DeclineReasonCardDeclined)
	case domain.ChargePending:
	}

	return nil, domain.ErrChargePending
}

func (s *Service) decline(ctx context.Context, payment *domain.Payment, reason domain.DeclineReason) (*domain.Payment, error) {
	err := s.payments.Move(ctx, payment.ID, domain.PaymentStatusAwaitingEvidence, domain.PaymentStatusDeclined, reason)
	if err != nil {
		return nil, err
	}

	return s.payments.Get(ctx, payment.MerchantID, payment.ID)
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
