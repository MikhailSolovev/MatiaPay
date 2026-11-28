// Package v1 serves matiapay.client.customer.card.v1.CardService.
package v1

import (
	"google.golang.org/grpc"

	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	cardv1.UnimplementedCardServiceServer
}

func New() *Server {
	return &Server{}
}

func (s *Server) Register(srv *grpc.Server) {
	cardv1.RegisterCardServiceServer(srv, s)
}
