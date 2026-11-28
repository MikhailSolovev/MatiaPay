package cases_test

import (
	"log/slog"
	"path"
	"testing"

	"github.com/stretchr/testify/require"
	"go.uber.org/fx"
	"go.uber.org/fx/fxtest"
	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/emptypb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app"
	appgrpc "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app/grpc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
	customerdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/device/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
	customerpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/payments/v1"
	merchantdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/device/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

// The whole service on a free port, as the apps reach it.
func connect(t *testing.T) *grpc.ClientConn {
	t.Helper()

	var server *appgrpc.App

	fxtest.New(t,
		app.DependenciesGraph(),
		fx.Replace(&config.AppConfig{GRPC: config.GRPC{Addr: "127.0.0.1:0"}}, slog.New(slog.DiscardHandler)),
		fx.Populate(&server),
	).RequireStart()

	conn, err := grpc.NewClient(server.Addr().String(), grpc.WithTransportCredentials(insecure.NewCredentials()))
	require.NoError(t, err)
	t.Cleanup(func() { _ = conn.Close() })

	return conn
}

func allConsents() []enrolmentv1.ConsentPurpose {
	return []enrolmentv1.ConsentPurpose{
		enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
		enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
		enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
	}
}

// One process serves both apps, each through its own services.
func TestEveryClientServiceIsServed(t *testing.T) {
	conn := connect(t)

	// One valid call per service. A service that is not registered answers "unknown service" instead.
	calls := map[string]proto.Message{
		merchantdevicev1.DeviceService_StartDeviceRegistration_FullMethodName: &merchantdevicev1.StartDeviceRegistrationRequest{},
		merchantpaymentsv1.PaymentService_ListPayments_FullMethodName:         &merchantpaymentsv1.ListPaymentsRequest{},
		accountv1.AccountService_GetAccount_FullMethodName:                    &accountv1.GetAccountRequest{},
		enrolmentv1.EnrolmentService_GiveConsent_FullMethodName: &enrolmentv1.GiveConsentRequest{
			Purposes: allConsents(), ConsentTextVersion: "2026-11",
		},
		cardv1.CardService_StartCardLink_FullMethodName:                 &cardv1.StartCardLinkRequest{},
		customerpaymentsv1.PaymentService_ListPayments_FullMethodName:   &customerpaymentsv1.ListPaymentsRequest{},
		customerdevicev1.DeviceService_RegisterPushToken_FullMethodName: &customerdevicev1.RegisterPushTokenRequest{ApnsToken: "a1b2"},
	}

	for method, request := range calls {
		err := conn.Invoke(t.Context(), method, request, &emptypb.Empty{})
		want := status.New(codes.Unimplemented, "method "+path.Base(method)+" not implemented")
		require.Equal(t, want.Proto(), status.Convert(err).Proto(), method)
	}
}

// A request that breaks a rule of its contract never reaches the handler.
func TestInvalidRequestIsRejected(t *testing.T) {
	conn := connect(t)

	calls := map[string]struct {
		method  string
		request proto.Message
	}{
		"required field missing": {
			merchantpaymentsv1.PaymentService_GetPayment_FullMethodName,
			&merchantpaymentsv1.GetPaymentRequest{},
		},
		"amount not positive": {
			merchantpaymentsv1.PaymentService_StartPayment_FullMethodName,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{Currency: "EUR"}},
		},
		"currency not ISO 4217": {
			merchantpaymentsv1.PaymentService_StartPayment_FullMethodName,
			&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "euro"}},
		},
		"page size over the limit": {
			customerpaymentsv1.PaymentService_ListPayments_FullMethodName,
			&customerpaymentsv1.ListPaymentsRequest{PageSize: 101},
		},
		"a consent purpose missing": {
			enrolmentv1.EnrolmentService_GiveConsent_FullMethodName,
			&enrolmentv1.GiveConsentRequest{Purposes: allConsents()[:2], ConsentTextVersion: "2026-11"},
		},
		"one selfie frame": {
			enrolmentv1.EnrolmentService_SubmitSelfie_FullMethodName,
			&enrolmentv1.SubmitSelfieRequest{Frames: [][]byte{{0xFF}}},
		},
	}

	for name, call := range calls {
		err := conn.Invoke(t.Context(), call.method, call.request, &emptypb.Empty{})
		require.Equal(t, codes.InvalidArgument, status.Code(err), "%s: %v", name, err)
	}
}

// A valid StartPayment passes the rules, so it reaches the handler.
func TestValidRequestReachesTheHandler(t *testing.T) {
	conn := connect(t)

	_, err := merchantpaymentsv1.NewPaymentServiceClient(conn).StartPayment(t.Context(),
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
	require.Equal(t, codes.Unimplemented, status.Code(err))
}

// Evidence with frames is bigger than the 4 MB gRPC default (tech 0002).
func TestLargeRequestIsAccepted(t *testing.T) {
	conn := connect(t)

	_, err := merchantpaymentsv1.NewPaymentServiceClient(conn).SubmitPaymentEvidence(t.Context(),
		&merchantpaymentsv1.SubmitPaymentEvidenceRequest{
			PaymentId: "MP-7Q4K-2291",
			Evidence:  make([]byte, 6<<20),
			KeyId:     "key",
			Assertion: []byte{1},
		})
	require.Equal(t, codes.Unimplemented, status.Code(err))
}
