// Package base holds the suite that every test of the whole service embeds. For each test it
// starts the core backend on a free port, as the apps reach it: MongoDB is real, the outer
// dependencies are mocks.
package base

import (
	"context"
	"crypto/rand"
	"crypto/x509"
	"encoding/hex"
	"log/slog"
	"time"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.uber.org/fx"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/metadata"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app"
	appgrpc "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app/grpc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face"
	facemocks "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face/mocks"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	jccmocks "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc/mocks"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/appattest/appattesttest"
	merchantdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/device/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
)

const (
	// DefaultTestTimeout is how long one test may take: Ctx ends then, so a call the service
	// never answers fails the test instead of hanging it.
	DefaultTestTimeout = 10 * time.Second

	// The container of `task core:mongo`. Each test gets its own database in it.
	mongoURI = "mongodb://127.0.0.1:27018/?directConnection=true&serverSelectionTimeoutMS=3000"

	// AppID is the merchant app the service accepts devices of.
	AppID = "TEAMID0000.com.matiapay.merchant"
	// MerchantToken is the bearer token of the merchant MerchantID.
	MerchantToken = "merchant-token"
	MerchantID    = "merchant-1"
	// OtherMerchantToken is the bearer token of another merchant.
	OtherMerchantToken = "other-merchant-token"

	// JCCURL, JCCUsername and JCCPassword are what the service calls the acquirer with.
	JCCURL      = "https://jcc.test/payment/rest"
	JCCUsername = "matiapay-api"
	JCCPassword = "api-password"
)

type Suite struct {
	suite.Suite

	// Mocks of the outer dependencies, new for every test: the clients of other services, never
	// a layer of our own code. A call that was not expected fails the test, and so does an
	// expected one that never came.
	FaceExternalClient *facemocks.MockExternalClient
	// JCCExternalClient is the HTTP client the JCC gateway is called with.
	JCCExternalClient *jccmocks.MockExternalClient

	// Apple stands for Apple's App Attest: it issues the keys of the iPhones in a test, and the
	// service trusts its root CA instead of Apple's. The check of those keys is the real one.
	Apple *appattesttest.Apple

	// Clients of the merchant services, calling as the merchant with MerchantToken.
	MerchantDeviceGRPCClient   merchantdevicev1.DeviceServiceClient
	MerchantPaymentsGRPCClient merchantpaymentsv1.PaymentServiceClient
	// Conn is the connection behind them, for a call to any other service.
	Conn *grpc.ClientConn

	// DB is the test's own database.
	DB  *mongo.Database
	Cfg *config.AppConfig

	Ctx       context.Context
	CtxCancel context.CancelFunc

	app  *fx.App
	addr string
}

func (s *Suite) BeforeTest(_, _ string) {
	s.fillConfig()

	s.Apple = appattesttest.NewApple()
	s.FaceExternalClient = facemocks.NewMockExternalClient(s.T())
	s.JCCExternalClient = jccmocks.NewMockExternalClient(s.T())

	var server *appgrpc.App

	s.app = fx.New(
		fx.NopLogger,
		app.DependenciesGraph(),
		fx.Decorate(
			func() *config.AppConfig { return s.Cfg },
			func() *slog.Logger { return slog.New(slog.DiscardHandler) },
			func() *x509.CertPool { return s.Apple.Roots() },
			func() face.ExternalClient { return s.FaceExternalClient },
			func() jcc.ExternalClient { return s.JCCExternalClient },
		),
		fx.Populate(&server, &s.DB),
	)

	s.Ctx, s.CtxCancel = context.WithTimeout(context.Background(), DefaultTestTimeout)
	s.Require().NoError(s.app.Start(s.Ctx))

	s.addr = server.Addr().String()
	s.Conn = s.Dial(MerchantToken)
	s.MerchantDeviceGRPCClient = merchantdevicev1.NewDeviceServiceClient(s.Conn)
	s.MerchantPaymentsGRPCClient = merchantpaymentsv1.NewPaymentServiceClient(s.Conn)
}

func (s *Suite) AfterTest(_, _ string) {
	defer s.CtxCancel()

	// A fresh context: the test may have used up its own.
	ctx, cancel := context.WithTimeout(context.Background(), DefaultTestTimeout)
	defer cancel()

	// Nil when the service did not even start.
	if s.DB != nil {
		s.NoError(s.DB.Drop(ctx))
	}

	s.Require().NoError(s.app.Stop(ctx))
}

// Dial connects to the service as the owner of the token; an empty token sends none.
func (s *Suite) Dial(token string) *grpc.ClientConn {
	conn, err := grpc.NewClient(s.addr,
		grpc.WithTransportCredentials(insecure.NewCredentials()),
		grpc.WithUnaryInterceptor(func(
			ctx context.Context, method string, req, reply any, cc *grpc.ClientConn, invoker grpc.UnaryInvoker, opts ...grpc.CallOption,
		) error {
			if token != "" {
				ctx = metadata.AppendToOutgoingContext(ctx, "authorization", "Bearer "+token)
			}

			return invoker(ctx, method, req, reply, cc, opts...)
		}),
	)
	s.Require().NoError(err)
	s.T().Cleanup(func() { _ = conn.Close() })

	return conn
}

func (s *Suite) fillConfig() {
	database := make([]byte, 6)
	_, _ = rand.Read(database)

	s.Cfg = &config.AppConfig{
		GRPC:      config.GRPC{Addr: "127.0.0.1:0"},
		Mongo:     config.Mongo{URI: mongoURI, Database: "test_" + hex.EncodeToString(database)},
		Face:      config.Face{Addr: "127.0.0.1:1"},
		JCC:       config.JCC{URL: JCCURL, Username: JCCUsername, Password: JCCPassword},
		AppAttest: config.AppAttest{AppID: AppID, Development: true},
		Merchant:  config.Merchant{Tokens: map[string]string{MerchantToken: MerchantID, OtherMerchantToken: "merchant-2"}},
		Decision: config.Decision{
			MinLiveness: 0.5, MinDepth: 0.5, Accept: 0.6, Reject: 0.4, MinMargin: 0.1, FaceOnlyLimitMinor: 5000,
		},
	}
}
