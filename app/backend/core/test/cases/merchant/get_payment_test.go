package merchant

import (
	"testing"

	"github.com/stretchr/testify/suite"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

type GetPaymentTestSuite struct {
	base.Suite
}

func TestGetPaymentSuite(t *testing.T) {
	suite.Run(t, new(GetPaymentTestSuite))
}

func (s *GetPaymentTestSuite) TestGetPayment() {
	// Given a payment the merchant started.
	started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
	s.Require().NoError(err)

	// When the app asks for it.
	got, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
		&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})

	// Then it gets the payment as it was started.
	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: started.GetPayment()}, got)
}

func (s *GetPaymentTestSuite) TestGetPayment_NotFound() {
	tests := []struct {
		name string
		// token is who asks.
		token string
		// paymentID is what they ask for, instead of the started payment.
		paymentID string
	}{
		{name: "a payment of another merchant", token: base.OtherMerchantToken},
		{name: "a payment that does not exist", token: base.MerchantToken, paymentID: "MP-7Q4K-2291"},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment the merchant started.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			paymentID := started.GetPayment().GetId()
			if tt.paymentID != "" {
				paymentID = tt.paymentID
			}

			// When someone asks for a payment that is not theirs to see.
			_, err = merchantpaymentsv1.NewPaymentServiceClient(s.Dial(tt.token)).
				GetPayment(s.Ctx, &merchantpaymentsv1.GetPaymentRequest{PaymentId: paymentID})

			// Then for them it does not exist.
			s.Require().Equal(codes.NotFound, status.Code(err), err)
		})
	}
}
