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
	ErrCardExists    = errors.New("a card is linked already: remove it first")
	ErrOrderNotFound = errors.New("acquirer knows no such order")

	// ErrEnrolmentOrder: enrolment goes consent, ID document, selfie, card.
	ErrEnrolmentOrder = errors.New("enrolment step out of order: the account shows what comes next")
	// ErrIDDocumentTaken: one document is one account.
	ErrIDDocumentTaken = errors.New("ID document belongs to another account")
)
