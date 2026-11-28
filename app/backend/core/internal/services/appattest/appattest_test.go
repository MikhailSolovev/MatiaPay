package appattest_test

import (
	"crypto/sha256"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/appattest"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/appattest/appattesttest"
)

const appID = "TEAMID0000.com.matiapay.merchant"

func TestAppleRoots(t *testing.T) {
	// Panics when the embedded certificate is broken.
	require.NotNil(t, appattest.AppleRoots())
}

func TestAttestation(t *testing.T) {
	apple := appattesttest.NewApple()
	verifier := appattest.New(appID, true, apple.Roots())
	challenge := sha256.Sum256([]byte("challenge"))
	otherChallenge := sha256.Sum256([]byte("other challenge"))

	tests := []struct {
		name string
		// attest returns the attestation object and the key id the app sends with it.
		attest  func(device *appattesttest.Device) ([]byte, string)
		wantErr string
	}{
		{
			name: "genuine key",
			attest: func(device *appattesttest.Device) ([]byte, string) {
				return device.Attest(challenge[:]), device.KeyID
			},
		},
		{
			name: "another challenge",
			attest: func(device *appattesttest.Device) ([]byte, string) {
				return device.Attest(otherChallenge[:]), device.KeyID
			},
			wantErr: "attestation is for another challenge",
		},
		{
			name: "certificate not from Apple",
			attest: func(*appattesttest.Device) ([]byte, string) {
				device := appattesttest.NewApple().NewDevice(appID)

				return device.Attest(challenge[:]), device.KeyID
			},
			wantErr: "certificate chain",
		},
		{
			name: "key id of another key",
			attest: func(device *appattesttest.Device) ([]byte, string) {
				return device.Attest(challenge[:]), apple.NewDevice(appID).KeyID
			},
			wantErr: "key id does not match the attested key",
		},
		{
			name: "key of another app",
			attest: func(device *appattesttest.Device) ([]byte, string) {
				device.AppID = "TEAMID0000.com.example.other"

				return device.Attest(challenge[:]), device.KeyID
			},
			wantErr: "key belongs to another app",
		},
		{
			name: "key already used",
			attest: func(device *appattesttest.Device) ([]byte, string) {
				device.Counter = 1

				return device.Attest(challenge[:]), device.KeyID
			},
			wantErr: "key was already used",
		},
		{
			name: "production key on a development server",
			attest: func(device *appattesttest.Device) ([]byte, string) {
				device.AAGUID = []byte("appattest\x00\x00\x00\x00\x00\x00\x00")

				return device.Attest(challenge[:]), device.KeyID
			},
			wantErr: "key is from another App Attest environment",
		},
		{
			name: "not CBOR",
			attest: func(device *appattesttest.Device) ([]byte, string) {
				return []byte("attestation"), device.KeyID
			},
			wantErr: "attestation object",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			object, keyID := tt.attest(apple.NewDevice(appID))

			publicKey, err := verifier.Attestation(object, keyID, challenge[:])
			if tt.wantErr != "" {
				require.ErrorIs(t, err, appattest.ErrInvalid)
				require.ErrorContains(t, err, tt.wantErr)

				return
			}

			require.NoError(t, err)
			require.NotEmpty(t, publicKey)
		})
	}
}

func TestAssertion(t *testing.T) {
	apple := appattesttest.NewApple()
	verifier := appattest.New(appID, true, apple.Roots())
	challenge := sha256.Sum256([]byte("challenge"))
	clientData := sha256.Sum256([]byte("nonce and evidence"))
	otherClientData := sha256.Sum256([]byte("nonce and other evidence"))

	device := apple.NewDevice(appID)
	publicKey, err := verifier.Attestation(device.Attest(challenge[:]), device.KeyID, challenge[:])
	require.NoError(t, err)

	otherDevice := apple.NewDevice(appID)
	otherApp := appattest.New("TEAMID0000.com.example.other", true, apple.Roots())

	// The counter grows with every assertion of the device.
	counter, err := verifier.Assertion(device.Assert(clientData[:]), publicKey, clientData[:])
	require.NoError(t, err)
	require.Equal(t, uint32(1), counter)

	counter, err = verifier.Assertion(device.Assert(clientData[:]), publicKey, clientData[:])
	require.NoError(t, err)
	require.Equal(t, uint32(2), counter)

	tests := []struct {
		name      string
		verifier  *appattest.Verifier
		assertion []byte
		wantErr   string
	}{
		{"signed over other data", verifier, device.Assert(otherClientData[:]), "signature does not match"},
		{"signed by another key", verifier, otherDevice.Assert(clientData[:]), "signature does not match"},
		{"for another app", otherApp, device.Assert(clientData[:]), "assertion is for another app"},
		{"not CBOR", verifier, []byte("assertion"), "assertion object"},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err = tt.verifier.Assertion(tt.assertion, publicKey, clientData[:])
			require.ErrorIs(t, err, appattest.ErrInvalid)
			require.ErrorContains(t, err, tt.wantErr)
		})
	}
}
