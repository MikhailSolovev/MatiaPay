package customer

import (
	"testing"
	"time"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	customerpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/payments/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

type ListPaymentsTestSuite struct {
	base.Suite
}

func TestListPaymentsSuite(t *testing.T) {
	suite.Run(t, new(ListPaymentsTestSuite))
}

func (s *ListPaymentsTestSuite) TestListPayments_ByPages() {
	// Given five payments at a merchant's till, a second apart: three the customer paid with
	// their face, one another customer paid, one nobody was recognised for. Who paid is set
	// straight in the database, to keep this test about what the customer sees: the whole way
	// there is in enrol_and_pay_test.go.
	firstAt := time.Now().UTC().Truncate(time.Millisecond)
	chargedTo := []string{base.CustomerID, base.OtherCustomerID, base.CustomerID, "", base.CustomerID}

	// The customer's own, newest first.
	var newestFirst []*customerpaymentsv1.Payment

	for i, customerID := range chargedTo {
		started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
		s.Require().NoError(err)

		createdAt := firstAt.Add(time.Duration(i) * time.Second)
		set := bson.M{"createdAt": createdAt}

		if customerID != "" {
			set["status"], set["customerId"] = "paid", customerID
		}

		_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(), bson.M{"$set": set})
		s.Require().NoError(err)

		if customerID == base.CustomerID {
			newestFirst = append([]*customerpaymentsv1.Payment{{
				Id:        started.GetPayment().GetId(),
				Amount:    &commonv1.Money{AmountMinor: 1250, Currency: "EUR"},
				Status:    commonv1.PaymentStatus_PAYMENT_STATUS_PAID,
				CreatedAt: timestamppb.New(createdAt),
			}}, newestFirst...)
		}
	}

	// When the customer's app asks for the first two.
	first, err := s.CustomerPaymentsGRPCClient.ListPayments(s.Ctx, &customerpaymentsv1.ListPaymentsRequest{PageSize: 2})

	// Then it gets the customer's two newest and a token for the rest.
	s.Require().NoError(err)
	s.Require().NotEmpty(first.GetNextPageToken())
	s.RequireProtoEQ(&customerpaymentsv1.ListPaymentsResponse{
		Payments: newestFirst[:2], NextPageToken: first.GetNextPageToken(),
	}, first)

	// When it asks for the next two with that token.
	second, err := s.CustomerPaymentsGRPCClient.ListPayments(s.Ctx,
		&customerpaymentsv1.ListPaymentsRequest{PageSize: 2, PageToken: first.GetNextPageToken()})

	// Then it gets the third and no token: that was the last page.
	s.Require().NoError(err)
	s.RequireProtoEQ(&customerpaymentsv1.ListPaymentsResponse{Payments: newestFirst[2:]}, second)

	// When it asks without a page size.
	all, err := s.CustomerPaymentsGRPCClient.ListPayments(s.Ctx, &customerpaymentsv1.ListPaymentsRequest{})

	// Then the default page holds all three, and none of anybody else.
	s.Require().NoError(err)
	s.RequireProtoEQ(&customerpaymentsv1.ListPaymentsResponse{Payments: newestFirst}, all)
}

func (s *ListPaymentsTestSuite) TestListPayments_UnknownPageToken() {
	// Given a payment another customer paid; set straight in the database, as in TestListPayments_ByPages.
	started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
	s.Require().NoError(err)

	_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
		bson.M{"$set": bson.M{"status": "paid", "customerId": base.OtherCustomerID}})
	s.Require().NoError(err)

	tests := []struct {
		name      string
		pageToken string
	}{
		{"a token the service never gave out", "guess"},
		{"a token of another customer's list", started.GetPayment().GetId()},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a page token that is not the customer's.

			// When the app lists payments with it.
			_, err = s.CustomerPaymentsGRPCClient.ListPayments(s.Ctx, &customerpaymentsv1.ListPaymentsRequest{PageToken: tt.pageToken})

			// Then it is refused as a bad request.
			s.Require().Equal(codes.InvalidArgument, status.Code(err), err)
		})
	}
}
