package merchant

import (
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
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
	// Given a merchant with four payments: three of the same millisecond and a newer one,
	// so the order has to hold across pages even without the time to tell them apart.
	sameTime := time.Now().UTC().Truncate(time.Millisecond)

	var payments []*merchantpaymentsv1.Payment

	for i := range 4 {
		started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
		s.Require().NoError(err)

		createdAt := sameTime
		if i == 3 {
			createdAt = sameTime.Add(time.Second)
		}

		_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
			bson.M{"$set": bson.M{"createdAt": createdAt}})
		s.Require().NoError(err)

		payment := started.GetPayment()
		payment.CreatedAt = timestamppb.New(createdAt)
		payments = append(payments, payment)
	}

	// Newest first; the same time by id, largest first.
	slices.SortFunc(payments[:3], func(a, b *merchantpaymentsv1.Payment) int { return strings.Compare(b.GetId(), a.GetId()) })
	newestFirst := append([]*merchantpaymentsv1.Payment{payments[3]}, payments[:3]...)

	// When the app asks for the first two.
	first, err := s.MerchantPaymentsGRPCClient.ListPayments(s.Ctx, &merchantpaymentsv1.ListPaymentsRequest{PageSize: 2})

	// Then it gets the two newest and a token for the rest.
	s.Require().NoError(err)
	s.Require().NotEmpty(first.GetNextPageToken())
	s.RequireProtoEQ(&merchantpaymentsv1.ListPaymentsResponse{
		Payments: newestFirst[:2], NextPageToken: first.GetNextPageToken(),
	}, first)

	// When it asks for the next two with that token.
	second, err := s.MerchantPaymentsGRPCClient.ListPayments(s.Ctx,
		&merchantpaymentsv1.ListPaymentsRequest{PageSize: 2, PageToken: first.GetNextPageToken()})

	// Then it gets the other two and no token: that was the last page.
	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.ListPaymentsResponse{Payments: newestFirst[2:]}, second)

	// When it asks without a page size.
	all, err := s.MerchantPaymentsGRPCClient.ListPayments(s.Ctx, &merchantpaymentsv1.ListPaymentsRequest{})

	// Then the default page holds all four.
	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.ListPaymentsResponse{Payments: newestFirst}, all)
}

func (s *ListPaymentsTestSuite) TestListPayments_OfAnotherMerchant() {
	// Given a payment of one merchant.
	_, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
	s.Require().NoError(err)

	// When another merchant lists their payments.
	got, err := merchantpaymentsv1.NewPaymentServiceClient(s.Dial(base.OtherMerchantToken)).
		ListPayments(s.Ctx, &merchantpaymentsv1.ListPaymentsRequest{})

	// Then they see none.
	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.ListPaymentsResponse{}, got)
}

func (s *ListPaymentsTestSuite) TestListPayments_UnknownPageToken() {
	// Given a page token the service never gave out.
	request := &merchantpaymentsv1.ListPaymentsRequest{PageToken: "guess"}

	// When the app lists payments with it.
	_, err := s.MerchantPaymentsGRPCClient.ListPayments(s.Ctx, request)

	// Then it is refused as a bad request.
	s.Require().Equal(codes.InvalidArgument, status.Code(err), err)
}
