package customer

import (
	"testing"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	customerpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/payments/v1"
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
	// Given a payment of €12.50 at a merchant's till.
	started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
	s.Require().NoError(err)

	// And the customer paid it with their face. Set straight in the database, to keep this
	// test about what the customer sees: the whole way there is in enrol_and_pay_test.go.
	_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
		bson.M{"$set": bson.M{"status": "paid", "customerId": base.CustomerID}})
	s.Require().NoError(err)

	// When the customer's app asks for the payment.
	got, err := s.CustomerPaymentsGRPCClient.GetPayment(s.Ctx,
		&customerpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})

	// Then it gets it, as paid.
	s.Require().NoError(err)
	s.RequireProtoEQ(&customerpaymentsv1.GetPaymentResponse{Payment: &customerpaymentsv1.Payment{
		Id:        started.GetPayment().GetId(),
		Amount:    &commonv1.Money{AmountMinor: 1250, Currency: "EUR"},
		Status:    commonv1.PaymentStatus_PAYMENT_STATUS_PAID,
		CreatedAt: started.GetPayment().GetCreatedAt(),
	}}, got)
}

func (s *GetPaymentTestSuite) TestGetPayment_NotFound() {
	tests := []struct {
		name string
		// chargedTo is the customer the payment was charged to; "" for nobody.
		chargedTo string
		// paymentID is what the customer asks for, instead of the payment.
		paymentID string
	}{
		{name: "a payment another customer paid", chargedTo: base.OtherCustomerID},
		{name: "a payment nobody was recognised for"},
		{name: "a payment that does not exist", chargedTo: base.CustomerID, paymentID: "MP-7Q4K-2291"},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment at a merchant's till, charged to a customer or to nobody. Set
			// straight in the database, as in TestGetPayment.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			if tt.chargedTo != "" {
				_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
					bson.M{"$set": bson.M{"status": "paid", "customerId": tt.chargedTo}})
				s.Require().NoError(err)
			}

			paymentID := started.GetPayment().GetId()
			if tt.paymentID != "" {
				paymentID = tt.paymentID
			}

			// When the customer's app asks for a payment that is not theirs to see.
			_, err = s.CustomerPaymentsGRPCClient.GetPayment(s.Ctx, &customerpaymentsv1.GetPaymentRequest{PaymentId: paymentID})

			// Then for them it does not exist.
			s.Require().Equal(codes.NotFound, status.Code(err), err)
		})
	}
}
