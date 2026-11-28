// Package v1 serves matiapay.client.customer.payments.v1.PaymentService.
package v1

import (
	"google.golang.org/grpc"

	paymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/payments/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	paymentsv1.UnimplementedPaymentServiceServer
}

func New() *Server {
	return &Server{}
}

func (s *Server) Register(srv *grpc.Server) {
	paymentsv1.RegisterPaymentServiceServer(srv, s)
}
