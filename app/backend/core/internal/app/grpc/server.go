package grpc

import (
	"context"
	"log/slog"
	"net"
	"runtime/debug"

	"buf.build/go/protovalidate"
	"github.com/grpc-ecosystem/go-grpc-middleware/v2/interceptors/logging"
	grpcprotovalidate "github.com/grpc-ecosystem/go-grpc-middleware/v2/interceptors/protovalidate"
	"github.com/grpc-ecosystem/go-grpc-middleware/v2/interceptors/recovery"
	"go.uber.org/fx"
	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/health"
	healthv1 "google.golang.org/grpc/health/grpc_health_v1"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	customerauth "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/auth"
	merchantauth "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/merchant/auth"
)

// Evidence and enrolment calls carry JPEG frames; the gRPC default is 4 MB (tech 0002).
const maxRecvMsgSizeBytes = 8 << 20

type Registrar interface {
	Register(srv *grpc.Server)
}

type App struct {
	logger     *slog.Logger
	gRPCServer *grpc.Server
	addr       string
	listener   net.Listener
}

func NewApp(lc fx.Lifecycle, logger *slog.Logger, cfg *config.AppConfig, registrars []Registrar) *App {
	accessLogger := logger.With("logger", "access")

	gRPCServer := grpc.NewServer(
		grpc.MaxRecvMsgSize(maxRecvMsgSizeBytes),
		grpc.ChainUnaryInterceptor(
			// One line per finished call: method, code, duration. Never payloads: they hold face images.
			logging.UnaryServerInterceptor(
				logging.LoggerFunc(func(ctx context.Context, level logging.Level, msg string, fields ...any) {
					accessLogger.Log(ctx, slog.Level(level), msg, fields...)
				}),
				logging.WithLogOnEvents(logging.FinishCall),
			),
			// Inside the access log, so it sees a panic as INTERNAL.
			recovery.UnaryServerInterceptor(recovery.WithRecoveryHandlerContext(func(ctx context.Context, p any) error {
				logger.ErrorContext(ctx, "panic in gRPC handler", "panic", p, "stack", string(debug.Stack()))

				return status.Error(codes.Internal, "internal error")
			})),
			errorInterceptor(logger),
			// Before the rules below: a caller without a token learns nothing about the requests.
			merchantauth.UnaryServerInterceptor(cfg.Merchant.Tokens),
			customerauth.UnaryServerInterceptor(cfg.Customer.Tokens),
			// The rules written in the contracts: a request that breaks one is INVALID_ARGUMENT (tech 0014).
			grpcprotovalidate.UnaryServerInterceptor(protovalidate.GlobalValidator),
		),
	)
	healthv1.RegisterHealthServer(gRPCServer, health.NewServer())

	for _, registrar := range registrars {
		registrar.Register(gRPCServer)
	}

	app := &App{
		logger:     logger,
		gRPCServer: gRPCServer,
		addr:       cfg.GRPC.Addr,
	}

	lc.Append(fx.Hook{
		OnStart: app.onStart,
		OnStop:  app.onStop,
	})

	return app
}

// Addr is the address the server listens on, known once the app has started.
func (a *App) Addr() net.Addr {
	return a.listener.Addr()
}

func AsRegistrar(f any) any {
	return fx.Annotate(
		f,
		fx.As(new(Registrar)),
		fx.ResultTags(`group:"grpcRegistrars"`),
	)
}

func (a *App) onStart(ctx context.Context) error {
	var lc net.ListenConfig

	listener, err := lc.Listen(ctx, "tcp", a.addr)
	if err != nil {
		return err
	}

	a.listener = listener
	a.logger.InfoContext(ctx, "Starting gRPC App", "addr", listener.Addr().String())

	go func() {
		if serveErr := a.gRPCServer.Serve(listener); serveErr != nil {
			a.logger.Error("grpc serve error", "error", serveErr)
		}
	}()

	return nil
}

// onStop lets calls in flight finish: a deploy stops the container with SIGTERM.
func (a *App) onStop(ctx context.Context) error {
	a.logger.InfoContext(ctx, "Stopping gRPC App")
	a.gRPCServer.GracefulStop()

	return nil
}
