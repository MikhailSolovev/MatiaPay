// Package server tests what the gRPC server does for every service.
package server

import (
	"path"
	"testing"

	"github.com/stretchr/testify/suite"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/emptypb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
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

// One process serves both apps, each through its own services.
func (s *ServerTestSuite) TestEveryCustomerServiceIsServed() {
	allConsents := []enrolmentv1.ConsentPurpose{
		enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
		enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
		enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
	}

	tests := []struct {
		name    string
		method  string
		request proto.Message
	}{
		{"account", accountv1.AccountService_GetAccount_FullMethodName, &accountv1.GetAccountRequest{}},
		{
			"enrolment", enrolmentv1.EnrolmentService_GiveConsent_FullMethodName,
			&enrolmentv1.GiveConsentRequest{Purposes: allConsents, ConsentTextVersion: "2026-11"},
		},
		{"card", cardv1.CardService_StartCardLink_FullMethodName, &cardv1.StartCardLinkRequest{}},
		{"payments", customerpaymentsv1.PaymentService_ListPayments_FullMethodName, &customerpaymentsv1.ListPaymentsRequest{}},
		{
			"device", customerdevicev1.DeviceService_RegisterPushToken_FullMethodName,
			&customerdevicev1.RegisterPushTokenRequest{ApnsToken: "a1b2"},
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a service of the customer app, which has no logic yet.

			// When the app makes a valid call to it.
			err := s.Conn.Invoke(s.Ctx, tt.method, tt.request, &emptypb.Empty{})

			// Then the service itself answers that the method is not there yet.
			// A service that is not registered would answer "unknown service".
			want := status.New(codes.Unimplemented, "method "+path.Base(tt.method)+" not implemented")
			s.RequireProtoEQ(want.Proto(), status.Convert(err).Proto())
		})
	}
}

// A request that breaks a rule of its contract never reaches the handler.
func (s *ServerTestSuite) TestInvalidRequestIsRejected() {
	tests := []struct {
		name    string
		method  string
		request proto.Message
	}{
		{
			"required field missing",
			merchantpaymentsv1.PaymentService_GetPayment_FullMethodName,
			&merchantpaymentsv1.GetPaymentRequest{},
		},
		{
			"amount not positive",
			merchantpaymentsv1.PaymentService_StartPayment_FullMethodName,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{Currency: "EUR"}},
		},
		{
			"currency not ISO 4217",
			merchantpaymentsv1.PaymentService_StartPayment_FullMethodName,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "euro"}},
		},
		{
			"page size over the limit",
			customerpaymentsv1.PaymentService_ListPayments_FullMethodName,
			&customerpaymentsv1.ListPaymentsRequest{PageSize: 101},
		},
		{
			"a consent purpose missing",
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
			enrolmentv1.EnrolmentService_SubmitSelfie_FullMethodName,
			&enrolmentv1.SubmitSelfieRequest{Frames: [][]byte{{0xFF}}},
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a request that breaks a rule written in its contract.

			// When the app sends it.
			err := s.Conn.Invoke(s.Ctx, tt.method, tt.request, &emptypb.Empty{})

			// Then the server refuses it.
			s.Require().Equal(codes.InvalidArgument, status.Code(err), err)
		})
	}
}

// Evidence with frames is bigger than the 4 MB gRPC default (tech 0002).
func (s *ServerTestSuite) TestLargeRequestIsAccepted() {
	// Given evidence with a 6 MB frame.
	evidence, err := proto.Marshal(&merchantpaymentsv1.PaymentEvidence{
		Frames:  []*merchantpaymentsv1.Frame{{Jpeg: make([]byte, 6<<20)}, {Jpeg: []byte{0xFF}}},
		Gesture: merchantpaymentsv1.Gesture_GESTURE_VICTORY,
	})
	s.Require().NoError(err)

	// When the merchant app sends it.
	_, err = s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
		PaymentId: "MP-7Q4K-2291",
		Evidence:  evidence,
		KeyId:     "key",
		Assertion: []byte{1},
	})

	// Then it gets through to the handler, which knows no such payment.
	s.Require().Equal(codes.NotFound, status.Code(err), err)
}
