// Package app wires the core backend: the gRPC API for the merchant and the customer
// iPhone apps, one process and one port, each app with its own services (tech 0003).
package app

import (
	"log/slog"

	"go.uber.org/fx"
	"go.uber.org/fx/fxevent"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app/grpc"
	applog "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/app/log"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/card/v1"
	customerdevicev1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/device/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/enrolment/v1"
	customerpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/payments/v1"
	merchantdevicev1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/device/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/payments/v1"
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
