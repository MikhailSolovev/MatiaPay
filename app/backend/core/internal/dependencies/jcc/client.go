// Package jcc is the client of the JCC payment gateway, the acquirer: it stores a customer's
// card, charges it and refunds it. The calls: https://gateway.jcc.com.cy/developer/en/integration/api/rest.html.
package jcc

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

const (
	// For one call to the gateway. A charge is three of them.
	timeout = 20 * time.Second
	// More than any answer of the gateway needs.
	maxAnswerBytes = 1 << 20

	// The gateway closes an order nobody paid within this time, so a charge we lost track of
	// ends by itself. It is also the time the payer has to pass 3-D Secure on their own phone:
	// the two minutes our own step-up gives them.
	orderLifetimeSeconds = "120"
	// tii=F: the customer starts the payment, with a stored card ("unscheduled CIT").
	// Never U (merchant-initiated): the payer is there and showed their face.
	customerInitiated = "F"
	// Nobody is redirected in a stored-card payment, but the gateway wants the address anyway.
	returnURL = "https://matiapay.invalid/"
	// The attribute of an order that holds the gateway's own id of it.
	gatewayOrderID = "mdOrder"
	// Parameters several calls of the gateway take.
	paramOrderNumber = "orderNumber"
	paramAmount      = "amount"

	// Values of orderStatus in getOrderStatusExtended.do.
	statusRegistered = 0
	statusDeposited  = 2
	statusRefunded   = 4
	statusACS        = 5
	statusDeclined   = 6
	statusPending    = 7
)

// The currency numbers of ISO 4217 the gateway wants, for the currencies we settle in.
var currencies = map[string]string{domain.CurrencyEUR: "978"}

type Client struct {
	logger   *slog.Logger
	client   ExternalClient
	url      string
	username string
	password string
}

// order is the gateway's answer about one order.
type order struct {
	// Status is nil when the answer has none.
	Status                *int   `json:"orderStatus"`
	ActionCode            int    `json:"actionCode"`
	ActionCodeDescription string `json:"actionCodeDescription"`
	Attributes            []struct {
		Name  string `json:"name"`
		Value string `json:"value"`
	} `json:"attributes"`
	// CardAuthInfo and BindingInfo: the card the order was paid with, and the gateway's token
	// of it when the card was stored.
	CardAuthInfo struct {
		MaskedPan string `json:"maskedPan"`
	} `json:"cardAuthInfo"`
	BindingInfo struct {
		BindingID string `json:"bindingId"`
	} `json:"bindingInfo"`
}

// errorCode is "0" in some answers of the gateway and 0 in others.
type errorCode string

func New(logger *slog.Logger, cfg *config.AppConfig, client ExternalClient) *Client {
	return &Client{
		logger:   logger,
		client:   client,
		url:      strings.TrimSuffix(cfg.JCC.URL, "/"),
		username: cfg.JCC.Username,
		password: cfg.JCC.Password,
	}
}

func NewExternalClient() ExternalClient {
	return &http.Client{Timeout: timeout}
}

// Pay charges the customer's stored card for the order and tells how it went.
// When an order with this number exists already, Pay only reports its state: the payment
// of an order is started once.
func (c *Client) Pay(ctx context.Context, payment domain.Order) (domain.Charge, error) {
	currency, ok := currencies[payment.Amount.Currency]
	if !ok {
		return domain.Charge{}, fmt.Errorf("%w: %s", domain.ErrCurrencyUnsupported, payment.Amount.Currency)
	}

	var registered struct {
		OrderID string `json:"orderId"`
	}

	err := c.call(ctx, "register.do", url.Values{
		paramOrderNumber:     {payment.Number},
		paramAmount:          {strconv.FormatInt(payment.Amount.AmountMinor, 10)},
		"currency":           {currency},
		"clientId":           {payment.CustomerID},
		"returnUrl":          {returnURL},
		"sessionTimeoutSecs": {orderLifetimeSeconds},
	}, &registered)
	if refusal, refused := errors.AsType[*gatewayError](err); refused && refusal.Code == errorDuplicateOrder {
		return c.State(ctx, payment.Number)
	}

	if err != nil {
		return domain.Charge{}, err
	}

	var charged struct {
		// ACSURL is there when the payer's bank asks for 3-D Secure.
		ACSURL string `json:"acsUrl"`
	}

	err = c.call(ctx, "paymentOrderBinding.do", url.Values{
		"mdOrder":   {registered.OrderID},
		"bindingId": {payment.BindingID},
		"tii":       {customerInitiated},
	}, &charged)
	if refusal, refused := errors.AsType[*gatewayError](err); refused {
		// The gateway would not even try the card: it is unknown or disabled, or our account
		// may not charge it. Nobody else can pay this order, so this is final.
		c.logger.ErrorContext(ctx, "jcc refused to charge the stored card",
			"order", payment.Number, "code", refusal.Code, "message", refusal.Message)

		return domain.Charge{State: domain.ChargeDeclined}, nil
	}

	if err != nil {
		return domain.Charge{}, err
	}

	if charged.ACSURL != "" {
		return domain.Charge{State: domain.ChargeNeedsConfirmation, OrderID: registered.OrderID}, nil
	}

	// The answer above says the call went through, not that the card was charged: only the
	// state of the order tells.
	return c.State(ctx, payment.Number)
}

// State tells how the charge of an order went; domain.ErrOrderNotFound when the gateway never got it.
func (c *Client) State(ctx context.Context, orderNumber string) (domain.Charge, error) {
	found, err := c.order(ctx, orderNumber)
	if err != nil {
		return domain.Charge{}, err
	}

	switch *found.Status {
	case statusDeposited:
		return domain.Charge{State: domain.ChargePaid}, nil
	case statusDeclined:
		c.logger.InfoContext(ctx, "jcc declined the card payment",
			"order", orderNumber, "actionCode", found.ActionCode, "description", found.ActionCodeDescription)

		return domain.Charge{State: domain.ChargeDeclined}, nil
	case statusACS:
		var orderID string

		if orderID, err = found.gatewayID(orderNumber); err != nil {
			return domain.Charge{}, err
		}

		return domain.Charge{State: domain.ChargeNeedsConfirmation, OrderID: orderID}, nil
	case statusRegistered, statusPending:
		return domain.Charge{State: domain.ChargePending}, nil
	}

	// Authorised only, reversed, refunded: nothing a one-step charge we just made can be.
	return domain.Charge{}, fmt.Errorf("jcc order %s: unexpected status %d", orderNumber, *found.Status)
}

// Refund gives the amount of a paid order back to the card. An order already refunded is left as it is.
func (c *Client) Refund(ctx context.Context, orderNumber string, amount domain.Money) error {
	found, err := c.order(ctx, orderNumber)
	if err != nil {
		return err
	}

	if *found.Status == statusRefunded {
		return nil
	}

	// refund.do takes the gateway's own id of the order, not our number.
	orderID, err := found.gatewayID(orderNumber)
	if err != nil {
		return err
	}

	return c.call(ctx, "refund.do", url.Values{
		"orderId":   {orderID},
		paramAmount: {strconv.FormatInt(amount.AmountMinor, 10)},
	}, nil)
}

// LinkCard registers an order that charges nothing and stores the card the customer types
// into the gateway's own form, so the card number never passes through us. It returns the
// gateway's id of the order, which the customer app opens that form with.
func (c *Client) LinkCard(ctx context.Context, orderNumber, customerID string) (string, error) {
	var registered struct {
		OrderID string `json:"orderId"`
	}

	err := c.call(ctx, "register.do", url.Values{
		paramOrderNumber: {orderNumber},
		paramAmount:      {"0"},
		"currency":       {currencies[domain.CurrencyEUR]},
		"clientId":       {customerID},
		"returnUrl":      {returnURL},
		// VERIFY: the bank checks the card, with 3-D Secure, and nothing is charged.
		// FORCE_CREATE_BINDING: the gateway stores the card for clientId.
		"features": {"VERIFY", "FORCE_CREATE_BINDING"},
	}, &registered)
	if err != nil {
		return "", err
	}

	return registered.OrderID, nil
}

// LinkedCard returns the card the gateway stored with the order of LinkCard;
// domain.ErrCardNotFound while the customer has not finished the gateway's form, and when the
// bank refused the card.
func (c *Client) LinkedCard(ctx context.Context, orderNumber string) (*domain.Card, error) {
	found, err := c.order(ctx, orderNumber)
	if errors.Is(err, domain.ErrOrderNotFound) {
		return nil, domain.ErrCardNotFound
	}

	if err != nil {
		return nil, err
	}

	if found.BindingInfo.BindingID == "" {
		return nil, domain.ErrCardNotFound
	}

	return &domain.Card{
		Status:       domain.CardActive,
		LinkOrder:    orderNumber,
		BindingID:    found.BindingInfo.BindingID,
		MaskedNumber: found.CardAuthInfo.MaskedPan,
	}, nil
}

// Unlink makes the gateway forget the stored card. A card already forgotten is left as it is.
func (c *Client) Unlink(ctx context.Context, bindingID string) error {
	err := c.call(ctx, "unBindCard.do", url.Values{"bindingId": {bindingID}}, nil)
	if refusal, refused := errors.AsType[*gatewayError](err); refused && refusal.Code == errorBindingInactive {
		return nil
	}

	return err
}

func (c *errorCode) UnmarshalJSON(data []byte) error {
	*c = errorCode(bytes.Trim(data, `"`))

	return nil
}

// gatewayID returns the gateway's own id of the order with our number.
func (o *order) gatewayID(orderNumber string) (string, error) {
	for _, attribute := range o.Attributes {
		if attribute.Name == gatewayOrderID && attribute.Value != "" {
			return attribute.Value, nil
		}
	}

	return "", fmt.Errorf("jcc order %s: the answer has no %s", orderNumber, gatewayOrderID)
}

func (c *Client) order(ctx context.Context, orderNumber string) (*order, error) {
	var found order

	err := c.call(ctx, "getOrderStatusExtended.do", url.Values{paramOrderNumber: {orderNumber}}, &found)
	if refusal, refused := errors.AsType[*gatewayError](err); refused && refusal.Code == errorOrderNotFound {
		return nil, domain.ErrOrderNotFound
	}

	if err != nil {
		return nil, err
	}

	if found.Status == nil {
		return nil, fmt.Errorf("jcc order %s: the answer has no status", orderNumber)
	}

	return &found, nil
}

// call posts the form to one method of the gateway and decodes its answer into result.
// A refusal of the gateway comes back as a *gatewayError.
func (c *Client) call(ctx context.Context, method string, form url.Values, result any) error {
	form.Set("userName", c.username)
	form.Set("password", c.password)

	request, err := http.NewRequestWithContext(ctx, http.MethodPost, c.url+"/"+method, strings.NewReader(form.Encode()))
	if err != nil {
		return fmt.Errorf("jcc %s: %w", method, err)
	}

	request.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	response, err := c.client.Do(request)
	if err != nil {
		// The error names the address, never the form: the password stays out of the log.
		return fmt.Errorf("jcc %s: %w", method, err)
	}

	defer func() { _ = response.Body.Close() }()

	body, err := io.ReadAll(io.LimitReader(response.Body, maxAnswerBytes))
	if err != nil {
		return fmt.Errorf("jcc %s: %w", method, err)
	}

	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("jcc %s: HTTP %d", method, response.StatusCode)
	}

	var answer struct {
		ErrorCode    errorCode `json:"errorCode"`
		ErrorMessage string    `json:"errorMessage"`
	}
	if err = json.Unmarshal(body, &answer); err != nil {
		return fmt.Errorf("jcc %s: answer is not JSON: %w", method, err)
	}

	// No code at all also means success.
	if answer.ErrorCode != "" && answer.ErrorCode != "0" {
		return &gatewayError{Method: method, Code: string(answer.ErrorCode), Message: answer.ErrorMessage}
	}

	if result == nil {
		return nil
	}

	if err = json.Unmarshal(body, result); err != nil {
		return fmt.Errorf("jcc %s: %w", method, err)
	}

	return nil
}
