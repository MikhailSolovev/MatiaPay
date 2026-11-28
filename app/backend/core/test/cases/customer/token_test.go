// Package customer tests the services of the customer app.
package customer

import (
	"testing"

	"github.com/stretchr/testify/suite"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	customerdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/device/v1"
)

type TokenTestSuite struct {
	base.Suite
}

func TestTokenSuite(t *testing.T) {
	suite.Run(t, new(TokenTestSuite))
}

func (s *TokenTestSuite) TestCallNeedsAKnownToken() {
	tests := []struct {
		name  string
		token string
	}{
		{"no token", ""},
		{"a token no customer has", "guess"},
		{"the token of a merchant", base.MerchantToken},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a caller who is not a customer we know.
			client := customerdevicev1.NewDeviceServiceClient(s.Dial(tt.token))

			// When they call a customer service, even with a request that breaks its contract.
			_, err := client.RegisterPushToken(s.Ctx, &customerdevicev1.RegisterPushTokenRequest{})

			// Then they are turned away before the request is looked at.
			s.Require().Equal(codes.Unauthenticated, status.Code(err), err)
		})
	}
}
