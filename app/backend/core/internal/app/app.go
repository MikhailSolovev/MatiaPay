// Package app wires the core backend: the gRPC API for the merchant and the customer
// iPhone apps, one process and one port, each app with its own services (tech 0003).
package app

import (
	"log/slog"
	"time"

	"go.uber.org/fx"
	"go.uber.org/fx/fxevent"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app/grpc"
	applog "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app/log"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app/mongo"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/card/v1"
	customerdevicev1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/device/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/enrolment/v1"
	customerpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/payments/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/payments/v1"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/attempts"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/cards"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/customers"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/payments"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/templates"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/charge"
	customeraccount "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/account"
	customercard "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/card"
	customerenrolment "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/enrolment"
	customerpayments "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/payments"
	merchantpayments "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/merchant/payments"
)

// The first start on a new database waits for MongoDB to build the vector index of the face
// templates, which takes longer than Fx's 15 seconds.
const startTimeout = 2 * time.Minute

func NewApp() *fx.App {
	return fx.New(
		DependenciesGraph(),
		fx.StartTimeout(startTimeout),
		fx.WithLogger(func(logger *slog.Logger) fxevent.Logger {
			return &fxevent.SlogLogger{Logger: logger}
		}),
	)
}

// DependenciesGraph is the whole dependency graph of the service.
// Tests start from it and replace only the parts they need.
func DependenciesGraph() fx.Option {
	return fx.Options(
		fx.Provide(
			config.New,
			applog.New,
			fx.Annotate(
				grpc.NewApp,
				fx.ParamTags(``, ``, ``, `group:"grpcRegistrars"`),
			),
			mongo.New,
			payments.New,
			attempts.New,
			templates.New,
			cards.New,
			customers.New,
			face.NewExternalClient,
			face.New,
			jcc.NewExternalClient,
			jcc.New,
			charge.New,
			merchantpayments.New,
			customerenrolment.New,
			customercard.New,
			customeraccount.New,
			customerpayments.New,
			// Merchant app.
			grpc.AsRegistrar(merchantpaymentsv1.New),
			// Customer app.
			grpc.AsRegistrar(accountv1.New),
			grpc.AsRegistrar(enrolmentv1.New),
			grpc.AsRegistrar(cardv1.New),
			grpc.AsRegistrar(customerpaymentsv1.New),
			grpc.AsRegistrar(customerdevicev1.New),
		),
		// Nothing depends on the gRPC server, so ask for it or fx will not start it.
		fx.Invoke(func(*grpc.App) {}),
	)
}
