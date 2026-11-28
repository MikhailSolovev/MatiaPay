package merchant

import (
	"io"
	"net/http"
	"net/url"
	"strings"
	"testing"

	"github.com/stretchr/testify/mock"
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

func (s *RefundPaymentTestSuite) TestRefundPayment() {
	tests := []struct {
		name string
		// refundAnswer is what the acquirer says to the refund.
		refundAnswer string
		wantCode     codes.Code
		// The stored payment after the call.
		wantStatus domain.PaymentStatus
	}{
		{
			name:         "the money goes back to the card",
			refundAnswer: `{"errorCode":0,"errorMessage":"Success"}`,
			wantCode:     codes.OK,
			wantStatus:   domain.PaymentStatusRefunded,
		},
		{
			name:         "the acquirer refuses the refund: the payment stays paid",
			refundAnswer: `{"errorCode":"7","errorMessage":"Refund is impossible for current transaction state"}`,
			wantCode:     codes.Internal,
			wantStatus:   domain.PaymentStatusPaid,
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a paid payment. Paying needs an enrolled customer, a device and a face, which
			// the evidence scenarios cover, so here the status is set in the database.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
				bson.M{"$set": bson.M{"status": domain.PaymentStatusPaid}})
			s.Require().NoError(err)

			// And an acquirer that has the order as charged, and is asked to refund all of it.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					body, _ := request.GetBody()
					form, _ := io.ReadAll(body)

					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do" && string(form) == url.Values{
						"userName": {base.JCCUsername}, "password": {base.JCCPassword},
						"orderNumber": {started.GetPayment().GetId()},
					}.Encode()
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(
					`{"errorCode":"0","orderStatus":2,"attributes":[{"name":"mdOrder","value":"order-1"}]}`,
				))}, nil).Once()

			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					body, _ := request.GetBody()
					form, _ := io.ReadAll(body)

					return request.URL.String() == base.JCCURL+"/refund.do" && string(form) == url.Values{
						"userName": {base.JCCUsername}, "password": {base.JCCPassword},
						"orderId": {"order-1"}, "amount": {"1250"},
					}.Encode()
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.refundAnswer))}, nil).Once()

			// When the merchant asks for a refund.
			_, err = s.MerchantPaymentsGRPCClient.RefundPayment(s.Ctx,
				&merchantpaymentsv1.RefundPaymentRequest{PaymentId: started.GetPayment().GetId()})

			// Then the payment is refunded only if the acquirer gave the money back.
			s.Require().Equal(tt.wantCode, status.Code(err), err)

			var payment domain.Payment

			err = s.DB.Collection("payments").FindOne(s.Ctx, bson.M{"_id": started.GetPayment().GetId()}).Decode(&payment)
			s.Require().NoError(err)
			s.Require().Equal(tt.wantStatus, payment.Status)
		})
	}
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
