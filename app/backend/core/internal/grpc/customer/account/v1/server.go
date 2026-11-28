// Package v1 serves matiapay.client.customer.account.v1.AccountService.
package v1

import (
	"google.golang.org/grpc"

	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	accountv1.UnimplementedAccountServiceServer
}

func New() *Server {
	return &Server{}
}

func (s *Server) Register(srv *grpc.Server) {
	accountv1.RegisterAccountServiceServer(srv, s)
}
