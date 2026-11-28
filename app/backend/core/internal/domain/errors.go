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
	// ErrCurrencyUnsupported: the acquirer settles in euro only.
	ErrCurrencyUnsupported = errors.New("currency is not supported: only EUR")
	// ErrChargePending: the acquirer has the card payment and no final answer yet.
	ErrChargePending = errors.New("the card payment is still in progress: ask for the payment again")
	ErrCardNotFound  = errors.New("customer has no active card")
	ErrOrderNotFound = errors.New("acquirer knows no such order")

	ErrChallengeUnknown    = errors.New("challenge is unknown, used or expired: start the registration again")
	ErrAttestationRejected = errors.New("attestation rejected")
	ErrDeviceExists        = errors.New("device is already registered")
	ErrDeviceNotFound      = errors.New("device not found")
)
