// Package v1 serves matiapay.client.customer.device.v1.DeviceService.
package v1

import (
	"google.golang.org/grpc"

	devicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/device/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	devicev1.UnimplementedDeviceServiceServer
}

func New() *Server {
	return &Server{}
}

func (s *Server) Register(srv *grpc.Server) {
	devicev1.RegisterDeviceServiceServer(srv, s)
}
