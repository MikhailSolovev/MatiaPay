// Package v1 serves matiapay.client.merchant.payments.v1.PaymentService.
package v1

import (
	"context"

	"buf.build/go/protovalidate"
	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/auth"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/merchant/payments"
	paymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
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

func (s *Server) StartPayment(ctx context.Context, req *paymentsv1.StartPaymentRequest) (*paymentsv1.StartPaymentResponse, error) {
	payment, err := s.payments.Start(ctx, auth.MerchantID(ctx), domain.Money{
		AmountMinor: req.GetAmount().GetAmountMinor(),
		Currency:    req.GetAmount().GetCurrency(),
	})
	if err != nil {
		return nil, err
	}

	return &paymentsv1.StartPaymentResponse{
		Payment:   paymentToProto(payment),
		Gesture:   gestureToProto[payment.Gesture],
		Nonce:     payment.Nonce,
		ExpiresAt: timestamppb.New(payment.ExpiresAt),
	}, nil
}

func (s *Server) SubmitPaymentEvidence(
	ctx context.Context, req *paymentsv1.SubmitPaymentEvidenceRequest,
) (*paymentsv1.SubmitPaymentEvidenceResponse, error) {
	// The evidence travels as bytes, so the rules of its contract are checked here, not by the server.
	var evidence paymentsv1.PaymentEvidence
	if err := proto.Unmarshal(req.GetEvidence(), &evidence); err != nil {
		return nil, status.Error(codes.InvalidArgument, "evidence: not a PaymentEvidence")
	}

	if err := protovalidate.Validate(&evidence); err != nil {
		return nil, status.Errorf(codes.InvalidArgument, "evidence: %s", err)
	}

	payment, err := s.payments.SubmitEvidence(ctx, auth.MerchantID(ctx), req.GetPaymentId(), evidenceFromProto(req, &evidence))
	if err != nil {
		return nil, err
	}

	return &paymentsv1.SubmitPaymentEvidenceResponse{Payment: paymentToProto(payment)}, nil
}

func (s *Server) GetPayment(ctx context.Context, req *paymentsv1.GetPaymentRequest) (*paymentsv1.GetPaymentResponse, error) {
	payment, err := s.payments.Get(ctx, auth.MerchantID(ctx), req.GetPaymentId())
	if err != nil {
		return nil, err
	}

	return &paymentsv1.GetPaymentResponse{Payment: paymentToProto(payment)}, nil
}

func (s *Server) ListPayments(ctx context.Context, req *paymentsv1.ListPaymentsRequest) (*paymentsv1.ListPaymentsResponse, error) {
	page, nextPageToken, err := s.payments.List(ctx, auth.MerchantID(ctx), int(req.GetPageSize()), req.GetPageToken())
	if err != nil {
		return nil, err
	}

	response := &paymentsv1.ListPaymentsResponse{NextPageToken: nextPageToken}
	for _, payment := range page {
		response.Payments = append(response.Payments, paymentToProto(payment))
	}

	return response, nil
}

func (s *Server) RefundPayment(ctx context.Context, req *paymentsv1.RefundPaymentRequest) (*paymentsv1.RefundPaymentResponse, error) {
	payment, err := s.payments.Refund(ctx, auth.MerchantID(ctx), req.GetPaymentId())
	if err != nil {
		return nil, err
	}

	return &paymentsv1.RefundPaymentResponse{Payment: paymentToProto(payment)}, nil
}
