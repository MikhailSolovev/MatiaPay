package grpc

import (
	"context"
	"errors"
	"log/slog"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

// The status code each domain error becomes. Any other error is INTERNAL.
var errorCodes = map[error]codes.Code{
	domain.ErrPaymentNotFound:     codes.NotFound,
	domain.ErrPageTokenBad:        codes.InvalidArgument,
	domain.ErrEvidenceInvalid:     codes.InvalidArgument,
	domain.ErrNotRefundable:       codes.FailedPrecondition,
	domain.ErrCurrencyUnsupported: codes.InvalidArgument,
	domain.ErrChargePending:       codes.Unavailable,
	domain.ErrChallengeUnknown:    codes.FailedPrecondition,
	domain.ErrAttestationRejected: codes.PermissionDenied,
	domain.ErrDeviceExists:        codes.AlreadyExists,
}

// errorInterceptor turns a handler's error into a status. The app sees only the text of the
// domain error; the full error, with its cause, goes to the log.
func errorInterceptor(logger *slog.Logger) grpc.UnaryServerInterceptor {
	return func(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
		resp, err := handler(ctx, req)
		if err == nil {
			return resp, nil
		}

		// Already a status: the handler chose the code itself.
		if _, ok := status.FromError(err); ok {
			return nil, err
		}

		// The caller went away or ran out of time: not our failure.
		if errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded) {
			return nil, status.FromContextError(err).Err()
		}

		for domainErr, code := range errorCodes {
			if errors.Is(err, domainErr) {
				logger.InfoContext(ctx, "call refused", "method", info.FullMethod, "error", err)

				return nil, status.Error(code, domainErr.Error())
			}
		}

		logger.ErrorContext(ctx, "call failed", "method", info.FullMethod, "error", err)

		return nil, status.Error(codes.Internal, "internal error")
	}
}
