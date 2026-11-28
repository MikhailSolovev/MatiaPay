// Package payments is the customer's side of their face payments: the history, and the
// confirmation of a payment the face alone was not enough for.
package payments

import (
	"context"
	"errors"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/cards"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/payments"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/charge"
)

const defaultPageSize = 20

type Service struct {
	payments *payments.Repository
	cards    *cards.Repository
	charges  *charge.Service
}

func New(paymentsRepo *payments.Repository, cardsRepo *cards.Repository, charges *charge.Service) *Service {
	return &Service{payments: paymentsRepo, cards: cardsRepo, charges: charges}
}

// Get returns a payment of the customer: one they are asked to confirm, or one that is, or
// is being, charged to them. It is returned where it stands now.
func (s *Service) Get(ctx context.Context, customerID, paymentID string) (*domain.Payment, error) {
	payment, err := s.payments.GetOfCustomer(ctx, customerID, paymentID)
	if err != nil {
		return nil, err
	}

	return s.charges.Refresh(ctx, payment)
}

// List returns a page of the customer's payments, newest first, and the token of the next
// page, empty on the last one. A pageSize of 0 picks the default.
func (s *Service) List(ctx context.Context, customerID string, pageSize int, pageToken string) ([]*domain.Payment, string, error) {
	if pageSize == 0 {
		pageSize = defaultPageSize
	}

	return s.payments.PageOfCustomer(ctx, customerID, pageSize, pageToken)
}

// Confirm is the customer's answer to a payment that waits for them: approved, their card is
// charged; rejected, the payment is declined. A payment that does not wait, or not any more,
// is returned as it is: the first answer stays. So is one that waits for their bank's
// 3-D Secure: that is answered in the acquirer's SDK, not here.
func (s *Service) Confirm(ctx context.Context, customerID, paymentID string, approve bool) (*domain.Payment, error) {
	payment, err := s.Get(ctx, customerID, paymentID)
	if err != nil {
		return nil, err
	}

	if payment.Status != domain.PaymentStatusAwaitingConfirmation {
		return payment, nil
	}

	if !approve {
		return s.charges.DeclineUnconfirmed(ctx, payment, domain.DeclineReasonRejectedByPayer)
	}

	bindingID, err := s.cards.ActiveBindingID(ctx, customerID)
	if errors.Is(err, domain.ErrCardNotFound) {
		// They removed the card while the payment waited.
		return s.charges.DeclineUnconfirmed(ctx, payment, domain.DeclineReasonCardDeclined)
	}

	if err != nil {
		return nil, err
	}

	return s.charges.Start(ctx, payment, customerID, bindingID)
}
