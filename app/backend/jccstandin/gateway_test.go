package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"reflect"
	"strings"
	"testing"
	"time"
)

// stand is a running stand-in with a clock the test moves.
type stand struct {
	t      *testing.T
	server *httptest.Server
	now    time.Time
	// Does not follow redirects: a test reads where the customer is sent.
	browser *http.Client
}

func start(t *testing.T) *stand {
	s := &stand{t: t, now: time.Date(2026, 11, 29, 12, 0, 0, 0, time.UTC)}
	s.server = httptest.NewServer(New(func() time.Time { return s.now }).Handler())
	s.browser = &http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	t.Cleanup(s.server.Close)

	return s
}

// call posts the form to one REST method, as the core's client does.
func (s *stand) call(method string, form url.Values) map[string]any {
	s.t.Helper()

	response, err := http.PostForm(s.server.URL+"/payment/rest/"+method, form)
	if err != nil {
		s.t.Fatal(err)
	}
	defer func() { _ = response.Body.Close() }()

	var answer map[string]any
	if err = json.NewDecoder(response.Body).Decode(&answer); err != nil {
		s.t.Fatal(err)
	}

	return answer
}

// press posts a button of the card form and returns where the customer is sent.
func (s *stand) press(action, order, answer string) string {
	s.t.Helper()

	response, err := s.browser.PostForm(s.server.URL+action, url.Values{"order": {order}, "answer": {answer}})
	if err != nil {
		s.t.Fatal(err)
	}
	defer func() { _ = response.Body.Close() }()

	return response.Header.Get("Location")
}

// answerBank is the call the customer app makes when the payer confirms or refuses; it returns the HTTP status.
func (s *stand) answerBank(order, answer string) int {
	s.t.Helper()

	response, err := http.PostForm(s.server.URL+"/payment/standin/bank", url.Values{"order": {order}, "answer": {answer}})
	if err != nil {
		s.t.Fatal(err)
	}
	_ = response.Body.Close()

	return response.StatusCode
}

func (s *stand) register(number, amount string, extra url.Values) string {
	s.t.Helper()

	form := url.Values{"orderNumber": {number}, "amount": {amount}, "returnUrl": {"https://matiapay.invalid/"}, "sessionTimeoutSecs": {"120"}}
	for key, values := range extra {
		form[key] = values
	}

	id, _ := s.call("register.do", form)["orderId"].(string)
	if id == "" {
		s.t.Fatal("register.do gave no orderId")
	}

	return id
}

// linkCard goes through the card form with one of the test cards and returns the token of the stored card.
func (s *stand) linkCard(number, kind string) string {
	s.t.Helper()

	id := s.register(number, "0", url.Values{"features": {"VERIFY", "FORCE_CREATE_BINDING"}, "sessionTimeoutSecs": nil})
	s.press("/payment/standin/card", id, kind)

	binding, _ := s.call("getOrderStatusExtended.do", url.Values{"orderNumber": {number}})["bindingInfo"].(map[string]any)
	token, _ := binding["bindingId"].(string)

	return token
}

func (s *stand) status(number string) any {
	s.t.Helper()

	return s.call("getOrderStatusExtended.do", url.Values{"orderNumber": {number}})["orderStatus"]
}

func equal(t *testing.T, got, want any) {
	t.Helper()

	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %#v, want %#v", got, want)
	}
}

func TestCardForm(t *testing.T) {
	cases := []struct{ kind, maskedPan string }{
		{kind: cardPays, maskedPan: "411111**1111"},
		{kind: cardDeclined, maskedPan: "400000**0002"},
		{kind: cardThreeDSecure, maskedPan: "555555**4444"},
	}

	for _, c := range cases {
		t.Run(c.kind, func(t *testing.T) {
			// Given an order that stores a card, as the core's LinkCard registers it.
			s := start(t)
			id := s.register("CL-1", "0", url.Values{"features": {"VERIFY", "FORCE_CREATE_BINDING"}})

			// Then no card is stored before the customer finished the form.
			_, stored := s.call("getOrderStatusExtended.do", url.Values{"orderNumber": {"CL-1"}})["bindingInfo"]
			equal(t, stored, false)

			// When the customer opens the form, which offers the three test cards, and picks one.
			page, err := http.Get(s.server.URL + "/payment/standin/card.html?mdOrder=" + id)
			if err != nil {
				t.Fatal(err)
			}
			body, _ := io.ReadAll(page.Body)
			_ = page.Body.Close()
			equal(t, page.StatusCode, http.StatusOK)
			equal(t, strings.Count(string(body), "<button"), 3)

			sentTo := s.press("/payment/standin/card", id, c.kind)

			// Then they are sent to the order's returnUrl and the order has that card.
			equal(t, sentTo, "https://matiapay.invalid/?orderId="+id)

			answer := s.call("getOrderStatusExtended.do", url.Values{"orderNumber": {"CL-1"}})
			equal(t, answer["cardAuthInfo"], any(map[string]any{"maskedPan": c.maskedPan}))

			token, _ := answer["bindingInfo"].(map[string]any)["bindingId"].(string)
			equal(t, strings.HasPrefix(token, "standin-card-"+c.kind+"-"), true)
		})
	}
}

func TestCardForm_UnknownCard(t *testing.T) {
	// Given an order that stores a card.
	s := start(t)
	id := s.register("CL-1", "0", url.Values{"features": {"VERIFY", "FORCE_CREATE_BINDING"}})

	// When the form is posted with a card that is not one of the three.
	s.press("/payment/standin/card", id, "gold")

	// Then no card is stored.
	_, stored := s.call("getOrderStatusExtended.do", url.Values{"orderNumber": {"CL-1"}})["bindingInfo"]
	equal(t, stored, false)
}

func TestCharge(t *testing.T) {
	cases := []struct {
		name string
		card string
		// What the payer answers in their app, when the bank asks: "yes", "no", or "late" for no answer in time.
		bank string
		want float64
	}{
		{name: "the card that pays", card: cardPays, want: statusDeposited},
		{name: "the card the bank declines", card: cardDeclined, want: statusDeclined},
		{name: "3-D Secure passed", card: cardThreeDSecure, bank: "yes", want: statusDeposited},
		{name: "3-D Secure refused", card: cardThreeDSecure, bank: "no", want: statusDeclined},
		{name: "3-D Secure not answered in time", card: cardThreeDSecure, bank: "late", want: statusDeclined},
	}

	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			// Given a stored card and a registered order.
			s := start(t)
			card := s.linkCard("CL-1", c.card)
			id := s.register("MP-1", "1250", nil)

			// When the core charges the card.
			answer := s.call("paymentOrderBinding.do", url.Values{"mdOrder": {id}, "bindingId": {card}, "tii": {"F"}})
			equal(t, answer["errorCode"], any("0"))

			// And the payer answers the bank, when it asks.
			_, asks := answer["acsUrl"]
			equal(t, asks, c.bank != "")

			switch c.bank {
			case "yes", "no":
				equal(t, s.status("MP-1"), any(float64(statusACS)))
				equal(t, s.answerBank(id, c.bank), http.StatusNoContent)
				// A second answer changes nothing.
				equal(t, s.answerBank(id, "yes"), http.StatusConflict)
			case "late":
				s.now = s.now.Add(121 * time.Second)
				equal(t, s.answerBank(id, "yes"), http.StatusConflict)
			}

			// Then the order ends as expected.
			equal(t, s.status("MP-1"), any(c.want))
		})
	}
}

func TestRefusals(t *testing.T) {
	// Given a stored card and a paid order.
	s := start(t)
	card := s.linkCard("CL-1", cardPays)
	paid := s.register("MP-1", "1250", nil)
	s.call("paymentOrderBinding.do", url.Values{"mdOrder": {paid}, "bindingId": {card}})

	// Then an order number is taken once.
	equal(t, s.call("register.do", url.Values{"orderNumber": {"MP-1"}, "amount": {"1"}})["errorCode"], any("1"))

	// And an unknown order is unknown.
	equal(t, s.call("getOrderStatusExtended.do", url.Values{"orderNumber": {"MP-9"}})["errorCode"], any("6"))

	// And a card that was never stored is not charged; the order stays registered.
	unpaid := s.register("MP-2", "1250", nil)
	equal(t, s.call("paymentOrderBinding.do", url.Values{"mdOrder": {unpaid}, "bindingId": {"00000000-0000-0000-0000-000000000000"}})["errorCode"], any("2"))
	equal(t, s.status("MP-2"), any(float64(statusRegistered)))

	// And only a paid order is refunded, once.
	equal(t, s.call("refund.do", url.Values{"orderId": {unpaid}, "amount": {"1250"}})["errorCode"], any("7"))
	equal(t, s.call("refund.do", url.Values{"orderId": {paid}, "amount": {"1250"}})["errorCode"], any("0"))
	equal(t, s.status("MP-1"), any(float64(statusRefunded)))
	equal(t, s.call("refund.do", url.Values{"orderId": {paid}, "amount": {"1250"}})["errorCode"], any("7"))

	// And a card is unlinked once, after which it is not charged.
	equal(t, s.call("unBindCard.do", url.Values{"bindingId": {card}})["errorCode"], any("0"))
	equal(t, s.call("unBindCard.do", url.Values{"bindingId": {card}})["errorCode"], any("2"))

	// And the bank answers only an order it knows.
	equal(t, s.answerBank("nobody", "yes"), http.StatusNotFound)

	next := s.register("MP-3", "1250", nil)
	equal(t, s.call("paymentOrderBinding.do", url.Values{"mdOrder": {next}, "bindingId": {card}})["errorCode"], any("2"))
}
