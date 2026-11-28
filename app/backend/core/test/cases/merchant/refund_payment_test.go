package merchant

import (
	"testing"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

type RefundPaymentTestSuite struct {
	base.Suite
}

func TestRefundPaymentSuite(t *testing.T) {
	suite.Run(t, new(RefundPaymentTestSuite))
}

func (s *RefundPaymentTestSuite) TestRefundPayment_NotRefunded() {
	tests := []struct {
		name string
		// status is what the payment has become since it was started; "" leaves it waiting for evidence.
		status domain.PaymentStatus
		// paymentID is what the merchant asks to refund, instead of the started payment.
		paymentID string
		want      codes.Code
	}{
		{name: "not paid yet", want: codes.FailedPrecondition},
		{name: "declined", status: domain.PaymentStatusDeclined, want: codes.FailedPrecondition},
		{name: "paid: the refund through the acquirer is not built yet", status: domain.PaymentStatusPaid, want: codes.Unimplemented},
		{name: "a payment that does not exist", paymentID: "MP-7Q4K-2291", want: codes.NotFound},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment the merchant started.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			if tt.status != "" {
				// No call leads to this state yet, so it is set in the database.
				_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
					bson.M{"$set": bson.M{"status": tt.status}})
				s.Require().NoError(err)
			}

			paymentID := started.GetPayment().GetId()
			if tt.paymentID != "" {
				paymentID = tt.paymentID
			}

			// When the merchant asks for a refund.
			_, err = s.MerchantPaymentsGRPCClient.RefundPayment(s.Ctx, &merchantpaymentsv1.RefundPaymentRequest{PaymentId: paymentID})

			// Then nothing is refunded.
			s.Require().Equal(tt.want, status.Code(err), err)
		})
	}
}

func (s *RefundPaymentTestSuite) TestRefundPayment_RefundedBefore() {
	// Given a payment that was refunded. No call leads to this state yet, so it is set in the database.
	started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
	s.Require().NoError(err)

	_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
		bson.M{"$set": bson.M{"status": domain.PaymentStatusRefunded}})
	s.Require().NoError(err)

	// When the merchant asks for the refund again.
	got, err := s.MerchantPaymentsGRPCClient.RefundPayment(s.Ctx,
		&merchantpaymentsv1.RefundPaymentRequest{PaymentId: started.GetPayment().GetId()})

	// Then they get the same refunded payment.
	want := proto.CloneOf(started.GetPayment())
	want.Status = commonv1.PaymentStatus_PAYMENT_STATUS_REFUNDED

	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.RefundPaymentResponse{Payment: want}, got)
}
