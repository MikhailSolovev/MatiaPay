package jcc

import "fmt"

// Values of errorCode in the gateway's answers.
const (
	// register.do: an order with this number exists already.
	errorDuplicateOrder = "1"
	// getOrderStatusExtended.do: the gateway knows no such order.
	errorOrderNotFound = "6"
	// unBindCard.do: the stored card is not active.
	errorBindingInactive = "2"
)

// gatewayError is the gateway's own refusal: it understood the call and said no.
type gatewayError struct {
	Method  string
	Code    string
	Message string
}

func (e *gatewayError) Error() string {
	return fmt.Sprintf("jcc %s: error %s: %s", e.Method, e.Code, e.Message)
}
