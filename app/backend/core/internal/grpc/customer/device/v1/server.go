// Package v1 serves matiapay.client.customer.device.v1.DeviceService.
package v1

import (
	"context"

	"google.golang.org/grpc"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/auth"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/account"
	devicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/device/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	devicev1.UnimplementedDeviceServiceServer

	accounts *account.Service
}

func New(accounts *account.Service) *Server {
	return &Server{accounts: accounts}
}

func (s *Server) Register(srv *grpc.Server) {
	devicev1.RegisterDeviceServiceServer(srv, s)
}

func (s *Server) RegisterPushToken(
	ctx context.Context, req *devicev1.RegisterPushTokenRequest,
) (*devicev1.RegisterPushTokenResponse, error) {
	if err := s.accounts.RegisterPushToken(ctx, auth.CustomerID(ctx), req.GetApnsToken()); err != nil {
		return nil, err
	}

	return &devicev1.RegisterPushTokenResponse{}, nil
}
