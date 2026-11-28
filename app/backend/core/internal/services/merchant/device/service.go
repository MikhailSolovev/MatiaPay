// Package device registers a merchant's iPhone with App Attest.
package device

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"fmt"
	"time"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/challenges"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/repositories/devices"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/appattest"
)

const (
	challengeBytes = 32
	// Time for the app to generate and attest a key; Apple's servers take part in it.
	challengeTTL = 5 * time.Minute
)

type Service struct {
	challenges *challenges.Repository
	devices    *devices.Repository
	verifier   *appattest.Verifier
}

func New(challengesRepo *challenges.Repository, devicesRepo *devices.Repository, verifier *appattest.Verifier) *Service {
	return &Service{challenges: challengesRepo, devices: devicesRepo, verifier: verifier}
}

// StartRegistration issues the one-time challenge the app attests its new key over.
func (s *Service) StartRegistration(ctx context.Context, merchantID string) (*domain.DeviceChallenge, error) {
	challenge := &domain.DeviceChallenge{
		Challenge:  make([]byte, challengeBytes),
		MerchantID: merchantID,
		ExpiresAt:  time.Now().Add(challengeTTL),
	}
	_, _ = rand.Read(challenge.Challenge) // never fails

	if err := s.challenges.Insert(ctx, challenge); err != nil {
		return nil, err
	}

	return challenge, nil
}

// Register accepts the attested key: from now on the device may send payment evidence.
func (s *Service) Register(ctx context.Context, merchantID string, challenge []byte, keyID string, attestation []byte) error {
	// First, so a challenge works once whatever the attestation turns out to be.
	if err := s.challenges.Consume(ctx, merchantID, challenge); err != nil {
		return err
	}

	// The app passes SHA-256(challenge) as clientDataHash to attestKey.
	clientDataHash := sha256.Sum256(challenge)

	publicKey, err := s.verifier.Attestation(attestation, keyID, clientDataHash[:])
	if err != nil {
		return fmt.Errorf("%w: %w", domain.ErrAttestationRejected, err)
	}

	return s.devices.Insert(ctx, &domain.Device{
		KeyID:      keyID,
		MerchantID: merchantID,
		PublicKey:  publicKey,
		CreatedAt:  time.Now(),
	})
}
