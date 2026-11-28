// Package domain holds the business entities and errors of the core backend.
package domain

import "errors"

// The gRPC server turns each of these into a status code; the text is what the app sees.
var (
	ErrPaymentNotFound = errors.New("payment not found")
	ErrPaymentExists   = errors.New("payment id is taken")
	ErrPageTokenBad    = errors.New("page token is not valid")
	ErrEvidenceInvalid = errors.New("evidence is not valid")
	ErrNotRefundable   = errors.New("only a paid payment can be refunded")
	// ErrAcquirerMissing: the card payment and refund through JCC are not built yet (tech 0015).
	ErrAcquirerMissing = errors.New("card payments are not implemented yet")

	ErrChallengeUnknown    = errors.New("challenge is unknown, used or expired: start the registration again")
	ErrAttestationRejected = errors.New("attestation rejected")
	ErrDeviceExists        = errors.New("device is already registered")
	ErrDeviceNotFound      = errors.New("device not found")
)
