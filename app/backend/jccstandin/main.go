// Command jccstandin stands in for JCC's payment gateway in local runs (tech 0026): JCC's
// sandbox does not let our account store cards, so nobody could link a card or be charged.
// It answers the calls the core's JCC client makes and serves the card form the customer app opens.
// The bank's 3-D Secure check is one call the app makes when the payer confirms. No card and no
// money is involved.
package main

import (
	"log/slog"
	"net/http"
	"os"
	"time"
)

func main() {
	addr := os.Getenv("ADDR")
	if addr == "" {
		addr = ":8081"
	}

	server := &http.Server{Addr: addr, Handler: New(time.Now).Handler(), ReadHeaderTimeout: 5 * time.Second}

	slog.Info("jcc stand-in listens", "addr", addr)

	if err := server.ListenAndServe(); err != nil {
		slog.Error("jcc stand-in stopped", "error", err)
		os.Exit(1)
	}
}
