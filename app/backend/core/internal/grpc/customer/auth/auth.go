// Package auth tells which customer makes a call to the customer services.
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

const customerServices = "matiapay.client.customer."

type customerIDKey struct{}

// UnaryServerInterceptor lets a call to a customer service through only with a known bearer
// token in the "authorization" metadata. tokens maps a token to its customer id.
// shortcut: static tokens from the config, replace when customer sign-in is designed (tech 0018).
func UnaryServerInterceptor(tokens map[string]string) grpc.UnaryServerInterceptor {
	return selector.UnaryServerInterceptor(
		grpcauth.UnaryServerInterceptor(func(ctx context.Context) (context.Context, error) {
			token, err := grpcauth.AuthFromMD(ctx, "bearer")
			if err != nil {
				return nil, err
			}

			// Every token is compared in constant time, so the answer time tells nothing about them.
			var customerID string
			for known, id := range tokens {
				if subtle.ConstantTimeCompare([]byte(known), []byte(token)) == 1 {
					customerID = id
				}
			}

			if customerID == "" {
				return nil, status.Error(codes.Unauthenticated, "unknown token")
			}

			return context.WithValue(ctx, customerIDKey{}, customerID), nil
		}),
		selector.MatchFunc(func(_ context.Context, call interceptors.CallMeta) bool {
			return strings.HasPrefix(call.Service, customerServices)
		}),
	)
}

// CustomerID is the customer the interceptor recognised.
func CustomerID(ctx context.Context) string {
	customerID, ok := ctx.Value(customerIDKey{}).(string)
	if !ok {
		// A handler bug, not a client's: the server turns the panic into INTERNAL.
		panic("auth: customer handler called without the auth interceptor")
	}

	return customerID
}
