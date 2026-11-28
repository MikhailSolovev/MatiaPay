// Package v1 serves matiapay.client.customer.card.v1.CardService.
package v1

import (
	"context"

	"google.golang.org/grpc"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/auth"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/card"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	cardv1.UnimplementedCardServiceServer

	cards *card.Service
}

func New(cards *card.Service) *Server {
	return &Server{cards: cards}
}

func (s *Server) Register(srv *grpc.Server) {
	cardv1.RegisterCardServiceServer(srv, s)
}

func (s *Server) StartCardLink(ctx context.Context, _ *cardv1.StartCardLinkRequest) (*cardv1.StartCardLinkResponse, error) {
	gatewayOrderID, err := s.cards.StartLink(ctx, auth.CustomerID(ctx))
	if err != nil {
		return nil, err
	}

	return &cardv1.StartCardLinkResponse{JccOrderId: gatewayOrderID}, nil
}

func (s *Server) RemoveCard(ctx context.Context, _ *cardv1.RemoveCardRequest) (*cardv1.RemoveCardResponse, error) {
	if err := s.cards.Remove(ctx, auth.CustomerID(ctx)); err != nil {
		return nil, err
	}

	return &cardv1.RemoveCardResponse{}, nil
}
