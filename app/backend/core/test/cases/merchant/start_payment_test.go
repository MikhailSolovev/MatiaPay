package merchant

import (
	"testing"
	"time"

	"github.com/stretchr/testify/suite"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

type StartPaymentTestSuite struct {
	base.Suite
}

func TestStartPaymentSuite(t *testing.T) {
	suite.Run(t, new(StartPaymentTestSuite))
}

func (s *StartPaymentTestSuite) TestStartPayment() {
	// Given a merchant at the till.
	before := time.Now()

	// When they enter €12.50.
	started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})

	// Then the server draws the id, the gesture, the nonce and the times.
	s.Require().NoError(err)

	payment := started.GetPayment()
	s.Require().Regexp(`^MP-[2-9A-HJ-NP-Z]{4}-\d{4}$`, payment.GetId())
	s.Require().WithinRange(payment.GetCreatedAt().AsTime(), before.Truncate(time.Millisecond), time.Now())
	s.Require().NotEqual(merchantpaymentsv1.Gesture_GESTURE_UNSPECIFIED, started.GetGesture())
	s.Require().Len(started.GetNonce(), 32)

	// And the payment waits for the evidence, for ten seconds.
	s.RequireProtoEQ(&merchantpaymentsv1.StartPaymentResponse{
		Payment: &merchantpaymentsv1.Payment{
			Id:        payment.GetId(),
			Amount:    &commonv1.Money{AmountMinor: 1250, Currency: "EUR"},
			Status:    commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_EVIDENCE,
			CreatedAt: payment.GetCreatedAt(),
		},
		Gesture:   started.GetGesture(),
		Nonce:     started.GetNonce(),
		ExpiresAt: timestamppb.New(payment.GetCreatedAt().AsTime().Add(10 * time.Second)),
	}, started)
}

func (s *StartPaymentTestSuite) TestStartPayment_CurrencyWeDoNotSettleIn() {
	// Given an amount in dollars, when the acquirer settles in euro only.
	request := &merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "USD"}}

	// When the merchant starts the payment.
	_, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx, request)

	// Then it is refused at once, not after the payer showed their face.
	s.Require().Equal(codes.InvalidArgument, status.Code(err), err)
}
