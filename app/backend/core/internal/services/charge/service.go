// Package charge takes a payment's amount from the payer's stored card and brings a payment
// that waits to where it stands now. Both apps lead here: the merchant's when the face alone
// is enough, the customer's when the payer confirms on their own phone. A charge the payer's
// bank asks 3-D Secure for waits until they pass it in their own app.
package charge

import (
	"context"
	"errors"
	"time"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/customers"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/payments"
)

// Longer than a call that started a charge can live. After it, a charge the acquirer
// never heard of is over: nothing was taken and nothing will be.
const window = 2 * time.Minute

type Service struct {
	payments  *payments.Repository
	customers *customers.Repository
	acquirer  *jcc.Client
}

func New(paymentsRepo *payments.Repository, customersRepo *customers.Repository, acquirer *jcc.Client) *Service {
	return &Service{payments: paymentsRepo, customers: customersRepo, acquirer: acquirer}
}

// Start takes the amount from the customer's stored card.
func (s *Service) Start(ctx context.Context, payment *domain.Payment, customerID, bindingID string) (*domain.Payment, error) {
	// The payer is known for sure now, by the face alone or by their own confirmation: from
	// here on the merchant sees their name.
	customer, err := s.customers.Get(ctx, customerID)
	if err != nil {
		return nil, err
	}

	// Mark the payment first. From here on only the acquirer knows whether money moved, and a
	// later call must ask it instead of deciding again: say, declining as expired a payment
	// whose card was charged.
	payment.CustomerID, payment.CustomerDisplayName, payment.ChargeStartedAt = customerID, customer.DisplayName, time.Now()

	started, err := s.payments.StartCharge(ctx, payment.ID, payment.Status, customerID, customer.DisplayName, payment.ChargeStartedAt)
	if err != nil {
		return nil, err
	}

	if !started {
		// A call that came first decided the payment or charges it now.
		return s.payments.Get(ctx, payment.MerchantID, payment.ID)
	}

	charged, err := s.acquirer.Pay(ctx, domain.Order{
		Number: payment.ID, Amount: payment.Amount, CustomerID: customerID, BindingID: bindingID,
	})
	if err != nil {
		return nil, err
	}

	return s.finish(ctx, payment, charged)
}

// Settle ends a payment whose charge was started by a call that never learned how it went.
// It only asks the acquirer: the charge of a payment is started once.
func (s *Service) Settle(ctx context.Context, payment *domain.Payment) (*domain.Payment, error) {
	charged, err := s.acquirer.State(ctx, payment.ID)
	if errors.Is(err, domain.ErrOrderNotFound) {
		if time.Since(payment.ChargeStartedAt) < window {
			// The call that started the charge may still be on its way to the acquirer.
			return nil, domain.ErrChargePending
		}

		// It never got there, and now it never will: nothing was taken.
		return s.Decline(ctx, payment, domain.DeclineReasonCardDeclined)
	}

	if err != nil {
		return nil, err
	}

	return s.finish(ctx, payment, charged)
}

// Refresh brings a payment that waits to where it stands now: a charge nobody saw the end of,
// or one the payer passes 3-D Secure for, is settled with the acquirer; a confirmation the
// payer did not give us in time is declined. Any other payment is returned as it is. The apps
// poll through it, so they get to the end.
func (s *Service) Refresh(ctx context.Context, payment *domain.Payment) (*domain.Payment, error) {
	if payment.ChargeInFlight() {
		settled, err := s.Settle(ctx, payment)
		if errors.Is(err, domain.ErrChargePending) {
			return payment, nil
		}

		return settled, err
	}

	if payment.Status == domain.PaymentStatusAwaitingConfirmation && !time.Now().Before(payment.ConfirmBy) {
		return s.DeclineUnconfirmed(ctx, payment, domain.DeclineReasonExpired)
	}

	return payment, nil
}

// Decline ends a payment as declined.
func (s *Service) Decline(ctx context.Context, payment *domain.Payment, reason domain.DeclineReason) (*domain.Payment, error) {
	if err := s.payments.Move(ctx, payment.ID, payment.Status, domain.PaymentStatusDeclined, reason); err != nil {
		return nil, err
	}

	return s.payments.Get(ctx, payment.MerchantID, payment.ID)
}

// DeclineUnconfirmed declines a payment that waits for the payer's confirmation, unless the
// payer has approved it meanwhile: then its charge is under way and it stays as it is.
func (s *Service) DeclineUnconfirmed(ctx context.Context, payment *domain.Payment, reason domain.DeclineReason) (*domain.Payment, error) {
	if err := s.payments.DeclineUnconfirmed(ctx, payment.ID, reason); err != nil {
		return nil, err
	}

	return s.payments.Get(ctx, payment.MerchantID, payment.ID)
}

// finish moves a payment to where the acquirer says its charge ended.
func (s *Service) finish(ctx context.Context, payment *domain.Payment, charged domain.Charge) (*domain.Payment, error) {
	switch charged.State {
	case domain.ChargePaid:
		if err := s.payments.Move(ctx, payment.ID, payment.Status, domain.PaymentStatusPaid, ""); err != nil {
			return nil, err
		}

		return s.payments.Get(ctx, payment.MerchantID, payment.ID)
	case domain.ChargeDeclined:
		return s.Decline(ctx, payment, domain.DeclineReasonCardDeclined)
	case domain.ChargeNeedsConfirmation:
		// The bank asks the payer for 3-D Secure: the payment waits until they pass it in their
		// own app (product decision 0011). Nobody here ends that wait: the acquirer closes an
		// order the payer does not confirm, and it then reads as declined.
		if payment.AwaitsThreeDS() {
			return payment, nil
		}

		if err := s.payments.AwaitThreeDS(ctx, payment.ID, payment.Status, charged.OrderID); err != nil {
			return nil, err
		}

		return s.payments.Get(ctx, payment.MerchantID, payment.ID)
	case domain.ChargePending:
	}

	return nil, domain.ErrChargePending
}
