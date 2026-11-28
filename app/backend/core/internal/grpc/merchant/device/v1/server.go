// Package v1 serves matiapay.client.merchant.device.v1.DeviceService.
package v1

import (
	"context"

	"google.golang.org/grpc"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/auth"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/merchant/device"
	devicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/device/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	devicev1.UnimplementedDeviceServiceServer

	devices *device.Service
}

func New(devices *device.Service) *Server {
	return &Server{devices: devices}
}

func (s *Server) Register(srv *grpc.Server) {
	devicev1.RegisterDeviceServiceServer(srv, s)
}

func (s *Server) StartDeviceRegistration(
	ctx context.Context, _ *devicev1.StartDeviceRegistrationRequest,
) (*devicev1.StartDeviceRegistrationResponse, error) {
	challenge, err := s.devices.StartRegistration(ctx, auth.MerchantID(ctx))
	if err != nil {
		return nil, err
	}

	return &devicev1.StartDeviceRegistrationResponse{
		Challenge: challenge.Challenge,
		ExpiresAt: timestamppb.New(challenge.ExpiresAt),
	}, nil
}

func (s *Server) RegisterDevice(ctx context.Context, req *devicev1.RegisterDeviceRequest) (*devicev1.RegisterDeviceResponse, error) {
	err := s.devices.Register(ctx, auth.MerchantID(ctx), req.GetChallenge(), req.GetKeyId(), req.GetAttestation())
	if err != nil {
		return nil, err
	}

	return &devicev1.RegisterDeviceResponse{}, nil
}
