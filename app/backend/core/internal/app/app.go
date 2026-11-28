// Package app wires the core backend: the gRPC API for the merchant and the customer
// iPhone apps, one process and one port, each app with its own services (tech 0003).
package app

import (
	"crypto/x509"
	"log/slog"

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
	merchantdevicev1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/device/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/payments/v1"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/attempts"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/cards"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/challenges"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/devices"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/payments"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/templates"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/appattest"
	merchantdevice "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/merchant/device"
	merchantpayments "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/merchant/payments"
)

func NewApp() *fx.App {
	return fx.New(
		DependenciesGraph(),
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
			challenges.New,
			devices.New,
			payments.New,
			attempts.New,
			templates.New,
			cards.New,
			face.NewExternalClient,
			face.New,
			jcc.NewExternalClient,
			jcc.New,
			// Requests of the merchant app must come from our app on a real iPhone (product decision 0002).
			appattest.AppleRoots,
			func(cfg *config.AppConfig, roots *x509.CertPool) *appattest.Verifier {
				return appattest.New(cfg.AppAttest.AppID, cfg.AppAttest.Development, roots)
			},
			merchantdevice.New,
			merchantpayments.New,
			// Merchant app.
			grpc.AsRegistrar(merchantdevicev1.New),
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
