// Package v1 serves matiapay.client.customer.enrolment.v1.EnrolmentService.
package v1

import (
	"google.golang.org/grpc"

	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	enrolmentv1.UnimplementedEnrolmentServiceServer
}

func New() *Server {
	return &Server{}
}

func (s *Server) Register(srv *grpc.Server) {
	enrolmentv1.RegisterEnrolmentServiceServer(srv, s)
}
