package domain

import "time"

// Device is a merchant's iPhone whose App Attest key we accepted.
type Device struct {
	// KeyID is the App Attest key id, base64.
	KeyID      string `bson:"_id"`
	MerchantID string `bson:"merchantId"`
	// PublicKey is the attested key, PKIX DER.
	PublicKey []byte `bson:"publicKey"`
	// Counter is the counter of the last assertion we accepted; 0 before the first one.
	Counter   int64     `bson:"counter"`
	CreatedAt time.Time `bson:"createdAt"`
}

// DeviceChallenge is the one-time value a new App Attest key is attested over.
type DeviceChallenge struct {
	Challenge  []byte    `bson:"_id"`
	MerchantID string    `bson:"merchantId"`
	ExpiresAt  time.Time `bson:"expiresAt"`
}
