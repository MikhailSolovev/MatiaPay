// Package account is the customer's account as a whole: how far enrolment got, the linked
// card, the phone pushes go to, and deleting the face data.
package account

import (
	"context"
	"errors"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/customers"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/templates"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/card"
)

type Service struct {
	customers *customers.Repository
	templates *templates.Repository
	cards     *card.Service
}

func New(customersRepo *customers.Repository, templatesRepo *templates.Repository, cards *card.Service) *Service {
	return &Service{customers: customersRepo, templates: templatesRepo, cards: cards}
}

// Get returns the customer and their linked card, nil when they have none.
func (s *Service) Get(ctx context.Context, customerID string) (*domain.Customer, *domain.Card, error) {
	customer, err := s.customers.Get(ctx, customerID)
	if err != nil {
		return nil, nil, err
	}

	linked, err := s.cards.Linked(ctx, customerID)
	if err != nil && !errors.Is(err, domain.ErrCardNotFound) {
		return nil, nil, err
	}

	return customer, linked, nil
}

// DeleteFaceData deletes the customer's face template and the face of their ID photo: nobody
// is recognised as them any more. To pay by face again they enrol again, from the ID document.
func (s *Service) DeleteFaceData(ctx context.Context, customerID string) error {
	// The template first: it is what the till matches. A failure after it leaves the account
	// saying "enrolled" with nothing to match, and the call is safe to repeat.
	if err := s.templates.Delete(ctx, customerID); err != nil {
		return err
	}

	return s.customers.DeleteFaceData(ctx, customerID)
}

// RegisterPushToken notes the APNs token of the customer's phone.
func (s *Service) RegisterPushToken(ctx context.Context, customerID, token string) error {
	return s.customers.SetPushToken(ctx, customerID, token)
}
