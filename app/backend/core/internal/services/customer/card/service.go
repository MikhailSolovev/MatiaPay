// Package card links the card face payments are charged to, and removes it. The card is typed
// into the acquirer's own form: we hold the acquirer's token of it, never its number.
package card

import (
	"context"
	"crypto/rand"
	"errors"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/cards"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/customers"
)

type Service struct {
	customers *customers.Repository
	cards     *cards.Repository
	acquirer  *jcc.Client
}

func New(customersRepo *customers.Repository, cardsRepo *cards.Repository, acquirer *jcc.Client) *Service {
	return &Service{customers: customersRepo, cards: cardsRepo, acquirer: acquirer}
}

// StartLink registers the acquirer's order the customer links a card with, and returns the
// acquirer's id of it, which the app opens the card form with.
func (s *Service) StartLink(ctx context.Context, customerID string) (string, error) {
	customer, err := s.customers.Get(ctx, customerID)
	if err != nil {
		return "", err
	}

	if !customer.Enrolled() {
		return "", domain.ErrEnrolmentOrder
	}

	// Before the acquirer is asked for an order nobody may use.
	card, err := s.cards.Get(ctx, customerID)
	if err != nil && !errors.Is(err, domain.ErrCardNotFound) {
		return "", err
	}

	if err == nil && card.Status == domain.CardActive {
		return "", domain.ErrCardExists
	}

	// Random: the acquirer takes an order number once, and a customer may start again.
	linkOrder := "CL-" + rand.Text()

	gatewayOrderID, err := s.acquirer.LinkCard(ctx, linkOrder, customerID)
	if err != nil {
		return "", err
	}

	if err = s.cards.StartLink(ctx, customerID, linkOrder); err != nil {
		return "", err
	}

	return gatewayOrderID, nil
}

// Linked returns the customer's linked card, domain.ErrCardNotFound when there is none.
// A card being linked is asked for at the acquirer, so the app that polls the account sees
// it the moment the customer has finished the acquirer's form.
func (s *Service) Linked(ctx context.Context, customerID string) (*domain.Card, error) {
	card, err := s.cards.Get(ctx, customerID)
	if err != nil {
		return nil, err
	}

	if card.Status == domain.CardActive {
		return card, nil
	}

	linked, err := s.acquirer.LinkedCard(ctx, card.LinkOrder)
	if err != nil {
		return nil, err
	}

	if err = s.cards.Activate(ctx, customerID, linked); err != nil {
		return nil, err
	}

	return linked, nil
}

// Remove makes the acquirer forget the customer's card: face pay stops until a new one is
// linked. A customer without a card is left as they are.
func (s *Service) Remove(ctx context.Context, customerID string) error {
	// Linked, not the stored card: the acquirer may hold a card whose linking we never saw the end of.
	card, err := s.Linked(ctx, customerID)
	if err != nil && !errors.Is(err, domain.ErrCardNotFound) {
		return err
	}

	if err == nil {
		if err = s.acquirer.Unlink(ctx, card.BindingID); err != nil {
			return err
		}
	}

	return s.cards.Delete(ctx, customerID)
}
