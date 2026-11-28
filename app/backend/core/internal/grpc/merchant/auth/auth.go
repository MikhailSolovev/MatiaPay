// Package auth tells which merchant makes a call to the merchant services.
package auth

import (
	"context"
	"crypto/subtle"
	"strings"

	"github.com/grpc-ecosystem/go-grpc-middleware/v2/interceptors"
	grpcauth "github.com/grpc-ecosystem/go-grpc-middleware/v2/interceptors/auth"
	"github.com/grpc-ecosystem/go-grpc-middleware/v2/interceptors/selector"
	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

const merchantServices = "matiapay.client.merchant."

type merchantIDKey struct{}

// UnaryServerInterceptor lets a call to a merchant service through only with a known bearer
// token in the "authorization" metadata. tokens maps a token to its merchant id.
// shortcut: static tokens from the config, replace when merchant sign-in is designed (tech 0015).
func UnaryServerInterceptor(tokens map[string]string) grpc.UnaryServerInterceptor {
	return selector.UnaryServerInterceptor(
		grpcauth.UnaryServerInterceptor(func(ctx context.Context) (context.Context, error) {
			token, err := grpcauth.AuthFromMD(ctx, "bearer")
			if err != nil {
				return nil, err
			}

			// Every token is compared in constant time, so the answer time tells nothing about them.
			var merchantID string
			for known, id := range tokens {
				if subtle.ConstantTimeCompare([]byte(known), []byte(token)) == 1 {
					merchantID = id
				}
			}

			if merchantID == "" {
				return nil, status.Error(codes.Unauthenticated, "unknown token")
			}

			return context.WithValue(ctx, merchantIDKey{}, merchantID), nil
		}),
		selector.MatchFunc(func(_ context.Context, call interceptors.CallMeta) bool {
			return strings.HasPrefix(call.Service, merchantServices)
		}),
	)
}

// MerchantID is the merchant the interceptor recognised.
func MerchantID(ctx context.Context) string {
	merchantID, ok := ctx.Value(merchantIDKey{}).(string)
	if !ok {
		// A handler bug, not a client's: the server turns the panic into INTERNAL.
		panic("auth: merchant handler called without the auth interceptor")
	}

	return merchantID
}
