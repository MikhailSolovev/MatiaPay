package merchant

import (
	"io"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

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

// A call that started a charge may never learn how it went: a timeout, a crash. The app polls
// the payment, and the poll asks the acquirer how the charge ended.
func (s *GetPaymentTestSuite) TestGetPayment_ChargeNeverFinished() {
	tests := []struct {
		name string
		// chargeStarted is how long ago the charge was started.
		chargeStarted time.Duration
		// statusAnswer is what the acquirer says about the order.
		statusAnswer string
		wantStatus   commonv1.PaymentStatus
		wantReason   merchantpaymentsv1.DeclineReason
	}{
		{
			name:          "the card was charged",
			chargeStarted: time.Second,
			statusAnswer:  `{"errorCode":"0","orderStatus":2,"actionCode":0}`,
			wantStatus:    commonv1.PaymentStatus_PAYMENT_STATUS_PAID,
		},
		{
			name:          "the bank declined the card",
			chargeStarted: time.Second,
			statusAnswer:  `{"errorCode":"0","orderStatus":6,"actionCode":116}`,
			wantStatus:    commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:    merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
		},
		{
			name:          "the acquirer has no answer yet: the payment keeps waiting",
			chargeStarted: time.Second,
			statusAnswer:  `{"errorCode":"0","orderStatus":7}`,
			wantStatus:    commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_EVIDENCE,
		},
		{
			name:          "the order has not reached the acquirer, and the call that sends it may still run",
			chargeStarted: time.Second,
			statusAnswer:  `{"errorCode":"6","errorMessage":"Order not found"}`,
			wantStatus:    commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_EVIDENCE,
		},
		{
			name:          "the order never reached the acquirer: nothing was taken",
			chargeStarted: 3 * time.Minute,
			statusAnswer:  `{"errorCode":"6","errorMessage":"Order not found"}`,
			wantStatus:    commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:    merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment whose charge was started and whose result nobody noted.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(), bson.M{"$set": bson.M{
				"customerId": bson.NewObjectID().Hex(), "chargeStartedAt": time.Now().Add(-tt.chargeStarted),
			}})
			s.Require().NoError(err)

			// And an acquirer that is asked about the order under the payment's id, and nothing else.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					body, _ := request.GetBody()
					form, _ := io.ReadAll(body)

					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do" && string(form) == url.Values{
						"userName": {base.JCCUsername}, "password": {base.JCCPassword},
						"orderNumber": {started.GetPayment().GetId()},
					}.Encode()
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.statusAnswer))}, nil).Once()

			// When the app asks for the payment.
			got, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})

			// Then it sees the payment where the acquirer says it ended, or still waiting.
			want := proto.CloneOf(started.GetPayment())
			want.Status = tt.wantStatus
			want.DeclineReason = tt.wantReason

			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: want}, got)
		})
	}
}

// A payment the face alone was not enough for waits for the payer's own phone
// (product decision 0007). The till polls it, and the poll ends the wait when the time runs out.
func (s *GetPaymentTestSuite) TestGetPayment_WaitsForThePayer() {
	tests := []struct {
		name string
		// timeLeft is how long the payer still has to answer; negative when the time ran out.
		timeLeft   time.Duration
		wantStatus commonv1.PaymentStatus
		wantReason merchantpaymentsv1.DeclineReason
	}{
		{
			name:       "the payer still has time to answer",
			timeLeft:   time.Minute,
			wantStatus: commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION,
		},
		{
			name:       "the payer did not answer in time",
			timeLeft:   -time.Second,
			wantStatus: commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_EXPIRED,
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment that waits for the payer's confirmation. Set straight in the
			// database, to keep this test about the poll: the whole way there is in
			// test/cases/customer/confirm_payment_test.go.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 6000, Currency: "EUR"}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(), bson.M{"$set": bson.M{
				"status": "awaiting_confirmation", "customerId": bson.NewObjectID().Hex(), "confirmBy": time.Now().Add(tt.timeLeft),
			}})
			s.Require().NoError(err)

			// When the app asks for the payment.
			got, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})

			// Then it still waits, or is declined as expired; nobody asked the acquirer for anything.
			want := proto.CloneOf(started.GetPayment())
			want.Status = tt.wantStatus
			want.DeclineReason = tt.wantReason

			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: want}, got)
		})
	}
}
