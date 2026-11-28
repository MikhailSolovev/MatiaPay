package merchant

import (
	"crypto/sha256"
	"testing"
	"time"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	merchantdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/device/v1"
)

type RegisterDeviceTestSuite struct {
	base.Suite
}

func TestRegisterDeviceSuite(t *testing.T) {
	suite.Run(t, new(RegisterDeviceTestSuite))
}

func (s *RegisterDeviceTestSuite) TestStartDeviceRegistration() {
	// Given a merchant who installed the app on their iPhone.
	before := time.Now()

	// When the app starts the registration of the device.
	started, err := s.MerchantDeviceGRPCClient.StartDeviceRegistration(s.Ctx, &merchantdevicev1.StartDeviceRegistrationRequest{})

	// Then it gets a random challenge that is good for five minutes.
	s.Require().NoError(err)
	s.Require().Len(started.GetChallenge(), 32)
	s.Require().WithinRange(started.GetExpiresAt().AsTime(), before.Add(5*time.Minute), time.Now().Add(5*time.Minute))
}

func (s *RegisterDeviceTestSuite) TestRegisterDevice() {
	tests := []struct {
		name string
		// One thing wrong in an otherwise honest registration.
		challengeUsed            bool
		challengeExpired         bool
		challengeOfOtherMerchant bool
		// attestedChallenge is what the device attests its key over, instead of the challenge it got.
		attestedChallenge []byte
		// appID is the app the device's key belongs to, instead of ours.
		appID            string
		deviceRegistered bool
		want             codes.Code
	}{
		{name: "genuine device", want: codes.OK},
		{name: "challenge used before", challengeUsed: true, want: codes.FailedPrecondition},
		{name: "challenge expired", challengeExpired: true, want: codes.FailedPrecondition},
		{name: "challenge of another merchant", challengeOfOtherMerchant: true, want: codes.FailedPrecondition},
		{name: "attestation for another challenge", attestedChallenge: []byte("another challenge"), want: codes.PermissionDenied},
		{name: "not our app", appID: "TEAMID0000.com.example.other", want: codes.PermissionDenied},
		{name: "device registered before", deviceRegistered: true, want: codes.AlreadyExists},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a merchant whose app got a challenge for the registration.
			challengeClient := s.MerchantDeviceGRPCClient
			if tt.challengeOfOtherMerchant {
				challengeClient = merchantdevicev1.NewDeviceServiceClient(s.Dial(base.OtherMerchantToken))
			}

			started, err := challengeClient.StartDeviceRegistration(s.Ctx, &merchantdevicev1.StartDeviceRegistrationRequest{})
			s.Require().NoError(err)

			if tt.challengeUsed {
				other := s.Apple.NewDevice(base.AppID)
				challengeHash := sha256.Sum256(started.GetChallenge())

				_, err = s.MerchantDeviceGRPCClient.RegisterDevice(s.Ctx, &merchantdevicev1.RegisterDeviceRequest{
					Challenge: started.GetChallenge(), KeyId: other.KeyID, Attestation: other.Attest(challengeHash[:]),
				})
				s.Require().NoError(err)
			}

			if tt.challengeExpired {
				_, err = s.DB.Collection("device_challenges").UpdateByID(s.Ctx, started.GetChallenge(),
					bson.M{"$set": bson.M{"expiresAt": time.Now().Add(-time.Second)}})
				s.Require().NoError(err)
			}

			// And an iPhone with an App Attest key for the app.
			appID := base.AppID
			if tt.appID != "" {
				appID = tt.appID
			}

			device := s.Apple.NewDevice(appID)

			if tt.deviceRegistered {
				earlier, startErr := s.MerchantDeviceGRPCClient.StartDeviceRegistration(s.Ctx, &merchantdevicev1.StartDeviceRegistrationRequest{})
				s.Require().NoError(startErr)

				earlierHash := sha256.Sum256(earlier.GetChallenge())

				_, err = s.MerchantDeviceGRPCClient.RegisterDevice(s.Ctx, &merchantdevicev1.RegisterDeviceRequest{
					Challenge: earlier.GetChallenge(), KeyId: device.KeyID, Attestation: device.Attest(earlierHash[:]),
				})
				s.Require().NoError(err)
			}

			attestedChallenge := started.GetChallenge()
			if tt.attestedChallenge != nil {
				attestedChallenge = tt.attestedChallenge
			}

			challengeHash := sha256.Sum256(attestedChallenge)

			// When the app attests the key over SHA-256(challenge) and sends the attestation.
			_, err = s.MerchantDeviceGRPCClient.RegisterDevice(s.Ctx, &merchantdevicev1.RegisterDeviceRequest{
				Challenge: started.GetChallenge(), KeyId: device.KeyID, Attestation: device.Attest(challengeHash[:]),
			})

			// Then only a genuine, new device with a fresh challenge of its own merchant is registered.
			s.Require().Equal(tt.want, status.Code(err), err)
		})
	}
}
