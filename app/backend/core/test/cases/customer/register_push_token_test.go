package customer

import (
	"testing"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	customerdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/device/v1"
)

type RegisterPushTokenTestSuite struct {
	base.Suite
}

func TestRegisterPushTokenSuite(t *testing.T) {
	suite.Run(t, new(RegisterPushTokenTestSuite))
}

func (s *RegisterPushTokenTestSuite) TestRegisterPushToken() {
	// Given a customer whose phone got a token from APNs.
	customerID, err := bson.ObjectIDFromHex(base.CustomerID)
	s.Require().NoError(err)

	// When the app registers it.
	_, err = s.CustomerDeviceGRPCClient.RegisterPushToken(s.Ctx, &customerdevicev1.RegisterPushTokenRequest{ApnsToken: "a1b2"})

	// Then we know where the customer's pushes go.
	s.Require().NoError(err)

	var stored bson.M

	err = s.DB.Collection("customers").FindOne(s.Ctx, bson.M{"_id": customerID}).Decode(&stored)
	s.Require().NoError(err)
	s.Require().Equal(bson.M{"_id": customerID, "pushToken": "a1b2"}, stored)

	// When APNs gives the phone a new token and the app registers that one.
	_, err = s.CustomerDeviceGRPCClient.RegisterPushToken(s.Ctx, &customerdevicev1.RegisterPushTokenRequest{ApnsToken: "c3d4"})

	// Then it takes the place of the old one.
	s.Require().NoError(err)

	err = s.DB.Collection("customers").FindOne(s.Ctx, bson.M{"_id": customerID}).Decode(&stored)
	s.Require().NoError(err)
	s.Require().Equal(bson.M{"_id": customerID, "pushToken": "c3d4"}, stored)
}
