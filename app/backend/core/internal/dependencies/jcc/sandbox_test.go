package jcc_test

import (
	"crypto/rand"
	"encoding/hex"
	"log/slog"
	"os"
	"strconv"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/jcc"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

// TestSandbox calls JCC's test gateway, to check that the client speaks its language.
// It leaves an order there on every run, so it runs only when asked for: `task core:sandbox`,
// which takes JCC_URL, JCC_USERNAME and JCC_PASSWORD from .env.
func TestSandbox(t *testing.T) {
	if os.Getenv("JCC_SANDBOX") == "" {
		t.Skip("runs with `task core:sandbox`")
	}

	// Given our API account at the sandbox and an order number nobody used.
	client := jcc.New(slog.New(slog.NewTextHandler(t.Output(), nil)), &config.AppConfig{JCC: config.JCC{
		URL: os.Getenv("JCC_URL"), Username: os.Getenv("JCC_USERNAME"), Password: os.Getenv("JCC_PASSWORD"),
	}}, jcc.NewExternalClient())

	random := make([]byte, 4)
	_, _ = rand.Read(random)
	number := "MP-TEST-" + hex.EncodeToString(random)

	// When we ask about the order before it exists.
	_, err := client.State(t.Context(), number)

	// Then the gateway does not know it.
	require.ErrorIs(t, err, domain.ErrOrderNotFound)

	// When we charge a card the gateway never stored.
	payment := domain.Order{
		Number:     number,
		Amount:     domain.Money{AmountMinor: 1250, Currency: domain.CurrencyEUR},
		CustomerID: "sandbox-customer",
		BindingID:  "00000000-0000-0000-0000-000000000000",
	}
	state, err := client.Pay(t.Context(), payment)

	// Then the order is registered and the charge is refused.
	require.NoError(t, err)
	require.Equal(t, domain.Charge{State: domain.ChargeDeclined}, state)

	// When we ask about the order now.
	state, err = client.State(t.Context(), number)

	// Then it is there, and nobody paid it.
	require.NoError(t, err)
	require.Equal(t, domain.Charge{State: domain.ChargePending}, state)

	// When we try to pay the same order number again.
	state, err = client.Pay(t.Context(), payment)

	// Then no second order is made: we learn the state of the first.
	require.NoError(t, err)
	require.Equal(t, domain.Charge{State: domain.ChargePending}, state)

	// When we refund the order nobody paid.
	err = client.Refund(t.Context(), number, payment.Amount)

	// Then the gateway refuses.
	require.Error(t, err)
	t.Log("refund of an unpaid order:", err)

	// When we ask which card the gateway stored with the order, which nobody paid.
	_, err = client.LinkedCard(t.Context(), number)

	// Then there is none.
	require.ErrorIs(t, err, domain.ErrCardNotFound)

	// When we ask it to forget a card it never stored.
	err = client.Unlink(t.Context(), payment.BindingID)

	// Then nothing is left to forget, and that is no error.
	require.NoError(t, err)

	// When we ask for an order that stores a card and charges nothing.
	gatewayOrderID, err := client.LinkCard(t.Context(), "CL-TEST-"+hex.EncodeToString(random), payment.CustomerID)

	// Then the gateway gives one, once JCC lets our account store cards. Until then it refuses.
	t.Log("order to link a card:", gatewayOrderID, err)
}

// TestSandbox_PaidOrder checks what needs a charged order: reading its state and refunding it.
// Our sandbox account cannot store cards, so the order is paid by hand: register it with
// register.do, pay it on the hosted page with one of JCC's test cards, and pass its number and
// amount in JCC_SANDBOX_PAID_ORDER and JCC_SANDBOX_PAID_AMOUNT. An order works once: it is refunded here.
func TestSandbox_PaidOrder(t *testing.T) {
	number := os.Getenv("JCC_SANDBOX_PAID_ORDER")
	if os.Getenv("JCC_SANDBOX") == "" || number == "" {
		t.Skip("runs with `task core:sandbox` and a paid order in JCC_SANDBOX_PAID_ORDER")
	}

	amountMinor, err := strconv.ParseInt(os.Getenv("JCC_SANDBOX_PAID_AMOUNT"), 10, 64)
	require.NoError(t, err)

	// Given our API account at the sandbox and an order whose card was charged.
	client := jcc.New(slog.New(slog.NewTextHandler(t.Output(), nil)), &config.AppConfig{JCC: config.JCC{
		URL: os.Getenv("JCC_URL"), Username: os.Getenv("JCC_USERNAME"), Password: os.Getenv("JCC_PASSWORD"),
	}}, jcc.NewExternalClient())

	// When we ask about the order.
	state, err := client.State(t.Context(), number)

	// Then it is paid.
	require.NoError(t, err)
	require.Equal(t, domain.Charge{State: domain.ChargePaid}, state)

	// When we refund all of it.
	err = client.Refund(t.Context(), number, domain.Money{AmountMinor: amountMinor, Currency: domain.CurrencyEUR})

	// Then the gateway gives the money back.
	require.NoError(t, err)

	// When we refund it again.
	err = client.Refund(t.Context(), number, domain.Money{AmountMinor: amountMinor, Currency: domain.CurrencyEUR})

	// Then nothing more happens: an order is refunded once.
	require.NoError(t, err)
}
