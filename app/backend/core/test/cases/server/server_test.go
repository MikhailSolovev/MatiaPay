// Package server tests what the gRPC server does for every service.
package server

import (
	"testing"

	"github.com/stretchr/testify/suite"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/emptypb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	customerdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/device/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
	customerpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/payments/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

type ServerTestSuite struct {
	base.Suite
}

func TestServerSuite(t *testing.T) {
	suite.Run(t, new(ServerTestSuite))
}

// A request that breaks a rule of its contract never reaches the handler.
func (s *ServerTestSuite) TestInvalidRequestIsRejected() {
	tests := []struct {
		name string
		// token is who calls: a merchant for a merchant service, a customer for a customer one.
		token   string
		method  string
		request proto.Message
	}{
		{
			"required field missing",
			base.MerchantToken,
			merchantpaymentsv1.PaymentService_GetPayment_FullMethodName,
			&merchantpaymentsv1.GetPaymentRequest{},
		},
		{
			"amount not positive",
			base.MerchantToken,
			merchantpaymentsv1.PaymentService_StartPayment_FullMethodName,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{Currency: "EUR"}},
		},
		{
			"currency not ISO 4217",
			base.MerchantToken,
			merchantpaymentsv1.PaymentService_StartPayment_FullMethodName,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "euro"}},
		},
		{
			"page size over the limit",
			base.CustomerToken,
			customerpaymentsv1.PaymentService_ListPayments_FullMethodName,
			&customerpaymentsv1.ListPaymentsRequest{PageSize: 101},
		},
		{
			"a consent purpose missing",
			base.CustomerToken,
			enrolmentv1.EnrolmentService_GiveConsent_FullMethodName,
			&enrolmentv1.GiveConsentRequest{
				Purposes: []enrolmentv1.ConsentPurpose{
					enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
					enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
				},
				ConsentTextVersion: "2026-11",
			},
		},
		{
			"one selfie frame",
			base.CustomerToken,
			enrolmentv1.EnrolmentService_SubmitSelfie_FullMethodName,
			&enrolmentv1.SubmitSelfieRequest{Frames: [][]byte{{0xFF}}},
		},
		{
			"no push token",
			base.CustomerToken,
			customerdevicev1.DeviceService_RegisterPushToken_FullMethodName,
			&customerdevicev1.RegisterPushTokenRequest{},
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a request that breaks a rule written in its contract.

			// When the app sends it.
			err := s.Dial(tt.token).Invoke(s.Ctx, tt.method, tt.request, &emptypb.Empty{})

			// Then the server refuses it.
			s.Require().Equal(codes.InvalidArgument, status.Code(err), err)
		})
	}
}

// Evidence with frames is bigger than the 4 MB gRPC default (tech 0002).
func (s *ServerTestSuite) TestLargeRequestIsAccepted() {
	// Given evidence with a 6 MB frame.
	evidence := &merchantpaymentsv1.PaymentEvidence{
		Frames:  []*merchantpaymentsv1.Frame{{Jpeg: make([]byte, 6<<20)}, {Jpeg: []byte{0xFF}}},
		Gesture: merchantpaymentsv1.Gesture_GESTURE_VICTORY,
	}

	// When the merchant app sends it.
	_, err := s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
		PaymentId: "MP-7Q4K-2291", Evidence: evidence,
	})

	// Then it gets through to the handler, which knows no such payment.
	s.Require().Equal(codes.NotFound, status.Code(err), err)
}
