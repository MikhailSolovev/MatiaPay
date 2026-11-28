// Package v1 serves matiapay.client.customer.payments.v1.PaymentService.
package v1

import (
	"context"

	"google.golang.org/grpc"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	common "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/common/v1"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/auth"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/payments"
	paymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/payments/v1"
)

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	paymentsv1.UnimplementedPaymentServiceServer

	payments *payments.Service
}

func New(paymentsService *payments.Service) *Server {
	return &Server{payments: paymentsService}
}

func (s *Server) Register(srv *grpc.Server) {
	paymentsv1.RegisterPaymentServiceServer(srv, s)
}

func (s *Server) GetPayment(ctx context.Context, req *paymentsv1.GetPaymentRequest) (*paymentsv1.GetPaymentResponse, error) {
	payment, err := s.payments.Get(ctx, auth.CustomerID(ctx), req.GetPaymentId())
	if err != nil {
		return nil, err
	}

	return &paymentsv1.GetPaymentResponse{Payment: paymentToProto(payment)}, nil
}

func (s *Server) ListPayments(ctx context.Context, req *paymentsv1.ListPaymentsRequest) (*paymentsv1.ListPaymentsResponse, error) {
	page, nextPageToken, err := s.payments.List(ctx, auth.CustomerID(ctx), int(req.GetPageSize()), req.GetPageToken())
	if err != nil {
		return nil, err
	}

	response := &paymentsv1.ListPaymentsResponse{NextPageToken: nextPageToken}
	for _, payment := range page {
		response.Payments = append(response.Payments, paymentToProto(payment))
	}

	return response, nil
}

func (s *Server) ConfirmPayment(ctx context.Context, req *paymentsv1.ConfirmPaymentRequest) (*paymentsv1.ConfirmPaymentResponse, error) {
	payment, err := s.payments.Confirm(ctx, auth.CustomerID(ctx), req.GetPaymentId(), req.GetApprove())
	if err != nil {
		return nil, err
	}

	return &paymentsv1.ConfirmPaymentResponse{Payment: paymentToProto(payment)}, nil
}

// paymentToProto leaves merchant_name empty: a merchant is only an id in the config until
// merchants have a record with a name.
func paymentToProto(payment *domain.Payment) *paymentsv1.Payment {
	response := &paymentsv1.Payment{
		Id:        payment.ID,
		Amount:    common.MoneyToProto(payment.Amount),
		Status:    common.PaymentStatusToProto[payment.Status],
		CreatedAt: timestamppb.New(payment.CreatedAt),
	}

	if payment.Status == domain.PaymentStatusAwaitingConfirmation {
		response.ConfirmationReason = paymentsv1.ConfirmationReason_CONFIRMATION_REASON_FACE_STEP_UP
	}

	if payment.AwaitsThreeDS() {
		response.ConfirmationReason = paymentsv1.ConfirmationReason_CONFIRMATION_REASON_THREE_DS
		response.JccOrderId = payment.ThreeDSOrderID
	}

	return response
}
