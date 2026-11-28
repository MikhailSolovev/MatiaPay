package jcc_test

import (
	"io"
	"log/slog"
	"net/http"
	"strings"
	"testing"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc/mocks"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

// What the client sends to each method of the gateway for the payment of the tests below,
// as the address and the form.
const (
	gateway = "https://jcc.test/payment/rest"

	registerCall = gateway + "/register.do?amount=1250&clientId=anna&currency=978&orderNumber=MP-7Q4K-2291" +
		"&password=api-password&returnUrl=https%3A%2F%2Fmatiapay.invalid%2F&sessionTimeoutSecs=120&userName=matiapay-api"
	chargeCall = gateway + "/paymentOrderBinding.do?bindingId=binding-1&mdOrder=order-1" +
		"&password=api-password&tii=F&userName=matiapay-api"
	statusCall = gateway + "/getOrderStatusExtended.do?orderNumber=MP-7Q4K-2291" +
		"&password=api-password&userName=matiapay-api"
	refundCall = gateway + "/refund.do?amount=1250&orderId=order-1" +
		"&password=api-password&userName=matiapay-api"
)

func TestClient_Pay(t *testing.T) {
	tests := []struct {
		name string
		// The gateway's answer to each call; "" when the call must not be made.
		registerAnswer string
		chargeAnswer   string
		statusAnswer   string
		// httpStatus is what the gateway answers every call with, instead of 200.
		httpStatus int
		want       domain.Charge
		wantErr    string
	}{
		{
			name:           "the card is charged",
			registerAnswer: `{"orderId":"order-1","formUrl":"https://jcc.test/payment/form?mdOrder=order-1"}`,
			chargeAnswer:   `{"redirect":"https://jcc.test/payment/finish?orderId=order-1","info":"Your order is proceeded","errorCode":0}`,
			statusAnswer:   `{"errorCode":"0","errorMessage":"Success","orderStatus":2,"actionCode":0}`,
			want:           domain.Charge{State: domain.ChargePaid},
		},
		{
			name:           "the bank declines the card",
			registerAnswer: `{"orderId":"order-1"}`,
			chargeAnswer:   `{"info":"Operation declined","errorCode":0}`,
			statusAnswer:   `{"errorCode":"0","orderStatus":6,"actionCode":116,"actionCodeDescription":"Not enough money"}`,
			want:           domain.Charge{State: domain.ChargeDeclined},
		},
		{
			name:           "the bank asks for 3-D Secure: the payer passes it with the gateway's id of the order",
			registerAnswer: `{"orderId":"order-1"}`,
			chargeAnswer:   `{"errorCode":0,"acsUrl":"https://acs.test/start","paReq":"eJxV","termUrl":"https://jcc.test/finish3ds"}`,
			want:           domain.Charge{State: domain.ChargeNeedsConfirmation, OrderID: "order-1"},
		},
		{
			name:           "the gateway does not know the card",
			registerAnswer: `{"orderId":"order-1"}`,
			chargeAnswer:   `{"error":"No binding found","errorCode":2,"errorMessage":"No binding found"}`,
			want:           domain.Charge{State: domain.ChargeDeclined},
		},
		{
			name:           "the order was registered by an earlier call: only its state is read",
			registerAnswer: `{"errorCode":"1","errorMessage":"Order number is duplicated, order with given order number is processed already"}`,
			statusAnswer:   `{"errorCode":"0","orderStatus":2,"actionCode":0}`,
			want:           domain.Charge{State: domain.ChargePaid},
		},
		{
			name:           "the gateway refuses our login",
			registerAnswer: `{"errorCode":"5","errorMessage":"Access denied"}`,
			wantErr:        "jcc register.do: error 5: Access denied",
		},
		{
			name:           "the gateway is down",
			registerAnswer: `Bad Gateway`,
			httpStatus:     http.StatusBadGateway,
			wantErr:        "jcc register.do: HTTP 502",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			// Given a gateway that answers each call it must get, and no other.
			httpStatus := http.StatusOK
			if tt.httpStatus != 0 {
				httpStatus = tt.httpStatus
			}

			gatewayMock := mocks.NewMockExternalClient(t)

			for call, answer := range map[string]string{
				registerCall: tt.registerAnswer, chargeCall: tt.chargeAnswer, statusCall: tt.statusAnswer,
			} {
				if answer == "" {
					continue
				}

				gatewayMock.EXPECT().
					Do(mock.MatchedBy(func(request *http.Request) bool {
						body, _ := request.GetBody()
						form, _ := io.ReadAll(body)

						return request.Method == http.MethodPost && request.URL.String()+"?"+string(form) == call
					})).
					Return(&http.Response{StatusCode: httpStatus, Body: io.NopCloser(strings.NewReader(answer))}, nil).Once()
			}

			client := jcc.New(slog.New(slog.DiscardHandler), &config.AppConfig{JCC: config.JCC{
				URL: gateway, Username: "matiapay-api", Password: "api-password",
			}}, gatewayMock)

			// When Anna's stored card is charged €12.50 for the payment.
			got, err := client.Pay(t.Context(), domain.Order{
				Number:     "MP-7Q4K-2291",
				Amount:     domain.Money{AmountMinor: 1250, Currency: "EUR"},
				CustomerID: "anna",
				BindingID:  "binding-1",
			})

			// Then the caller learns how the charge went.
			if tt.wantErr != "" {
				require.EqualError(t, err, tt.wantErr)

				return
			}

			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}

func TestClient_Pay_CurrencyWeDoNotSettleIn(t *testing.T) {
	// Given a gateway that must not be called at all.
	client := jcc.New(slog.New(slog.DiscardHandler), &config.AppConfig{JCC: config.JCC{URL: gateway}},
		mocks.NewMockExternalClient(t))

	// When a charge in dollars is asked for.
	_, err := client.Pay(t.Context(), domain.Order{Number: "MP-7Q4K-2291", Amount: domain.Money{AmountMinor: 1250, Currency: "USD"}})

	// Then it is refused before anything is sent.
	require.ErrorIs(t, err, domain.ErrCurrencyUnsupported)
}

func TestClient_State(t *testing.T) {
	tests := []struct {
		name    string
		answer  string
		want    domain.Charge
		wantErr string
	}{
		{name: "registered, nobody paid yet", answer: `{"errorCode":"0","orderStatus":0}`, want: domain.Charge{State: domain.ChargePending}},
		{name: "charged", answer: `{"errorCode":"0","orderStatus":2}`, want: domain.Charge{State: domain.ChargePaid}},
		{
			name:   "the bank started 3-D Secure",
			answer: `{"errorCode":"0","orderStatus":5,"attributes":[{"name":"mdOrder","value":"order-1"}]}`,
			want:   domain.Charge{State: domain.ChargeNeedsConfirmation, OrderID: "order-1"},
		},
		{
			name:    "the bank started 3-D Secure, and the answer does not say with which id the payer passes it",
			answer:  `{"errorCode":"0","orderStatus":5}`,
			wantErr: "jcc order MP-7Q4K-2291: the answer has no mdOrder",
		},
		{name: "declined", answer: `{"errorCode":"0","orderStatus":6,"actionCode":116}`, want: domain.Charge{State: domain.ChargeDeclined}},
		{name: "being processed", answer: `{"errorCode":"0","orderStatus":7}`, want: domain.Charge{State: domain.ChargePending}},
		{
			name:    "refunded: not something a charge we just made can be",
			answer:  `{"errorCode":"0","orderStatus":4}`,
			wantErr: "jcc order MP-7Q4K-2291: unexpected status 4",
		},
		{
			name:    "the gateway never got the order",
			answer:  `{"errorCode":"6","errorMessage":"Order not found"}`,
			wantErr: domain.ErrOrderNotFound.Error(),
		},
		{
			name:    "the gateway refuses our login",
			answer:  `{"errorCode":"5","errorMessage":"Access denied"}`,
			wantErr: "jcc getOrderStatusExtended.do: error 5: Access denied",
		},
		{
			name:    "an answer without a status",
			answer:  `{"errorCode":"0"}`,
			wantErr: "jcc order MP-7Q4K-2291: the answer has no status",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			// Given a gateway that answers the question about the order.
			gatewayMock := mocks.NewMockExternalClient(t)
			gatewayMock.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					body, _ := request.GetBody()
					form, _ := io.ReadAll(body)

					return request.URL.String()+"?"+string(form) == statusCall
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.answer))}, nil).Once()

			client := jcc.New(slog.New(slog.DiscardHandler), &config.AppConfig{JCC: config.JCC{
				URL: gateway, Username: "matiapay-api", Password: "api-password",
			}}, gatewayMock)

			// When the state of the order is asked for.
			got, err := client.State(t.Context(), "MP-7Q4K-2291")

			// Then it is told in our own terms.
			if tt.wantErr != "" {
				require.EqualError(t, err, tt.wantErr)

				return
			}

			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}

func TestClient_Refund(t *testing.T) {
	tests := []struct {
		name string
		// The gateway's answer to each call; "" when the call must not be made.
		statusAnswer string
		refundAnswer string
		wantErr      string
	}{
		{
			name:         "a paid order",
			statusAnswer: `{"errorCode":"0","orderStatus":2,"attributes":[{"name":"mdOrder","value":"order-1"}]}`,
			refundAnswer: `{"errorCode":0,"errorMessage":"Success"}`,
		},
		{
			name:         "an order refunded before is left as it is",
			statusAnswer: `{"errorCode":"0","orderStatus":4,"attributes":[{"name":"mdOrder","value":"order-1"}]}`,
		},
		{
			name:         "the gateway refuses the refund",
			statusAnswer: `{"errorCode":"0","orderStatus":0,"attributes":[{"name":"mdOrder","value":"order-1"}]}`,
			refundAnswer: `{"errorCode":"7","errorMessage":"Refund is impossible for current transaction state"}`,
			wantErr:      "jcc refund.do: error 7: Refund is impossible for current transaction state",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			// Given a gateway that answers each call it must get, and no other.
			gatewayMock := mocks.NewMockExternalClient(t)

			for call, answer := range map[string]string{statusCall: tt.statusAnswer, refundCall: tt.refundAnswer} {
				if answer == "" {
					continue
				}

				gatewayMock.EXPECT().
					Do(mock.MatchedBy(func(request *http.Request) bool {
						body, _ := request.GetBody()
						form, _ := io.ReadAll(body)

						return request.URL.String()+"?"+string(form) == call
					})).
					Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(answer))}, nil).Once()
			}

			client := jcc.New(slog.New(slog.DiscardHandler), &config.AppConfig{JCC: config.JCC{
				URL: gateway, Username: "matiapay-api", Password: "api-password",
			}}, gatewayMock)

			// When the €12.50 of the payment is refunded.
			err := client.Refund(t.Context(), "MP-7Q4K-2291", domain.Money{AmountMinor: 1250, Currency: "EUR"})

			// Then the money goes back once, or the caller learns why not.
			if tt.wantErr != "" {
				require.EqualError(t, err, tt.wantErr)

				return
			}

			require.NoError(t, err)
		})
	}
}
