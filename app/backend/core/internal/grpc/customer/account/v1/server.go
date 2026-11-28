// Package v1 serves matiapay.client.customer.account.v1.AccountService.
package v1

import (
	"context"

	"google.golang.org/grpc"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/auth"
	enrolment "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/enrolment/v1"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/account"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	accountv1.UnimplementedAccountServiceServer

	accounts *account.Service
}

func New(accounts *account.Service) *Server {
	return &Server{accounts: accounts}
}

func (s *Server) Register(srv *grpc.Server) {
	accountv1.RegisterAccountServiceServer(srv, s)
}

func (s *Server) GetAccount(ctx context.Context, _ *accountv1.GetAccountRequest) (*accountv1.GetAccountResponse, error) {
	customer, card, err := s.accounts.Get(ctx, auth.CustomerID(ctx))
	if err != nil {
		return nil, err
	}

	response := &accountv1.Account{
		DisplayName:    customer.DisplayName,
		ConsentGiven:   customer.Consent != nil,
		IdDocument:     enrolment.StepStatusToProto[customer.IDDocument],
		Face:           enrolment.StepStatusToProto[customer.Face],
		FacePayEnabled: customer.Enrolled() && card != nil,
	}
	if card != nil {
		response.Card = &cardv1.Card{MaskedNumber: card.MaskedNumber}
	}

	return &accountv1.GetAccountResponse{Account: response}, nil
}

func (s *Server) DeleteFaceData(ctx context.Context, _ *accountv1.DeleteFaceDataRequest) (*accountv1.DeleteFaceDataResponse, error) {
	if err := s.accounts.DeleteFaceData(ctx, auth.CustomerID(ctx)); err != nil {
		return nil, err
	}

	return &accountv1.DeleteFaceDataResponse{}, nil
}
