// Package merchant tests the services of the merchant app.
package merchant

import (
	"testing"

	"github.com/stretchr/testify/suite"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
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
		{"a token no merchant has", "guess"},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a caller who is not a merchant we know.
			client := merchantpaymentsv1.NewPaymentServiceClient(s.Dial(tt.token))

			// When they call a merchant service, even with a request that breaks its contract.
			_, err := client.GetPayment(s.Ctx, &merchantpaymentsv1.GetPaymentRequest{})

			// Then they are turned away before the request is looked at.
			s.Require().Equal(codes.Unauthenticated, status.Code(err), err)
		})
	}
}
