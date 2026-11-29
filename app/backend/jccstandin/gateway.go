package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"html/template"
	"log/slog"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Values of orderStatus and errorCode, as the core's JCC client reads them.
const (
	statusRegistered = 0
	statusDeposited  = 2
	statusRefunded   = 4
	statusACS        = 5
	statusDeclined   = 6

	errorDuplicateOrder  = "1"
	errorBindingInactive = "2"
	errorOrderNotFound   = "6"
	errorWrongState      = "7"
)

// The test cards of the card form. The card picks how its charges go, as the test cards of a
// real sandbox do, so every path of the apps can be played.
const (
	cardPays         = "pays"
	cardDeclined     = "declined"
	cardThreeDSecure = "3ds"
)

type card struct {
	kind string
	// As the gateway reports a stored card, and as the card form prints it.
	maskedPan string
	number    string
	// What the card form says about the card: a short badge and one line.
	badge string
	note  string
	// The badge's icon: the inside of a 24 x 24 stroked SVG.
	icon template.HTML
}

var cards = []card{
	{
		kind: cardPays, maskedPan: "411111**1111", number: "4111 11•• •••• 1111",
		badge: "Pays", note: "Every payment goes through",
		icon: `<circle cx="12" cy="12" r="9"/><path d="m8.5 12.5 2.5 2.5 4.5-5"/>`,
	},
	{
		kind: cardDeclined, maskedPan: "400000**0002", number: "4000 00•• •••• 0002",
		badge: "Declined", note: "The bank declines every payment",
		icon: `<circle cx="12" cy="12" r="9"/><path d="m9 9 6 6m0-6-6 6"/>`,
	},
	{
		kind: cardThreeDSecure, maskedPan: "555555**4444", number: "5555 55•• •••• 4444",
		badge: "3-D Secure", note: "The bank asks you to confirm every payment",
		icon: `<path d="M12 3 5 6v5c0 4.5 3 8.3 7 10 4-1.7 7-5.5 7-10V6z"/><path d="m9 12 2 2 4-4"/>`,
	},
}

// The token of a stored card is this prefix, the card's kind and a random part. The token alone
// tells the card, so a card linked before a restart of the stand-in still works.
const bindingPrefix = "standin-card-"

type order struct {
	id        string
	number    string
	amount    int64
	returnURL string
	// The order of a card form: it charges nothing and stores the card.
	storesCard bool
	status     int
	actionCode int
	action     string
	bindingID  string
	// Zero for an order that never closes by itself.
	expires time.Time
}

// Gateway is the state of the stand-in.
// shortcut: orders live in memory and a restart forgets them; `task down` drops the core's data too.
type Gateway struct {
	now func() time.Time

	mu       sync.Mutex
	orders   map[string]*order
	byNumber map[string]*order
	unlinked map[string]bool
}

func New(now func() time.Time) *Gateway {
	return &Gateway{now: now, orders: map[string]*order{}, byNumber: map[string]*order{}, unlinked: map[string]bool{}}
}

func (g *Gateway) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("POST /payment/rest/{method}", g.rest)
	mux.HandleFunc("GET /payment/standin/card.html", g.cardPage)
	mux.HandleFunc("POST /payment/standin/card", g.finishCard)
	mux.HandleFunc("POST /payment/standin/bank", g.answerBank)

	return mux
}

// rest answers the calls of the core's JCC client. Like the gateway it answers 200 with an
// errorCode. The form holds the API password: it is never logged.
func (g *Gateway) rest(w http.ResponseWriter, r *http.Request) {
	if err := r.ParseForm(); err != nil {
		http.Error(w, "form expected", http.StatusBadRequest)
		return
	}

	g.mu.Lock()
	defer g.mu.Unlock()

	var answer map[string]any

	switch method := r.PathValue("method"); method {
	case "register.do":
		answer = g.register(r.PostForm)
	case "paymentOrderBinding.do":
		answer = g.pay(r.PostForm)
	case "getOrderStatusExtended.do":
		answer = g.status(r.PostForm.Get("orderNumber"))
	case "refund.do":
		answer = g.refund(r.PostForm.Get("orderId"))
	case "unBindCard.do":
		answer = g.unlink(r.PostForm.Get("bindingId"))
	default:
		http.NotFound(w, r)
		return
	}

	slog.Info("jcc stand-in", "method", r.PathValue("method"), "order", r.PostForm.Get("orderNumber")+r.PostForm.Get("mdOrder")+r.PostForm.Get("orderId"), "errorCode", answer["errorCode"])

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(answer)
}

func (g *Gateway) register(form url.Values) map[string]any {
	number := form.Get("orderNumber")
	if g.byNumber[number] != nil {
		return refusal(errorDuplicateOrder, "Order with this number was already processed")
	}

	amount, _ := strconv.ParseInt(form.Get("amount"), 10, 64)
	random := make([]byte, 16)
	_, _ = rand.Read(random)

	registered := &order{
		id:         hex.EncodeToString(random),
		number:     number,
		amount:     amount,
		returnURL:  form.Get("returnUrl"),
		storesCard: slices.Contains(form["features"], "FORCE_CREATE_BINDING"),
	}
	if seconds, err := strconv.Atoi(form.Get("sessionTimeoutSecs")); err == nil {
		registered.expires = g.now().Add(time.Duration(seconds) * time.Second)
	}

	g.orders[registered.id], g.byNumber[number] = registered, registered

	return map[string]any{"errorCode": "0", "orderId": registered.id}
}

func (g *Gateway) pay(form url.Values) map[string]any {
	found := g.open(form.Get("mdOrder"))
	if found == nil {
		return refusal(errorOrderNotFound, "No such order")
	}

	bindingID := form.Get("bindingId")

	stored, ok := cardOf(bindingID)
	if !ok || g.unlinked[bindingID] {
		// The order stays registered: nobody paid it.
		return refusal(errorBindingInactive, "Binding is not active")
	}

	found.bindingID = bindingID

	switch stored.kind {
	case cardThreeDSecure:
		found.status = statusACS
		// The core only looks whether there is an address: with it the charge waits for the payer.
		return map[string]any{"errorCode": "0", "acsUrl": "/payment/standin/bank"}
	case cardDeclined:
		found.decline(116, "Not sufficient funds")
	default:
		found.status = statusDeposited
	}

	return map[string]any{"errorCode": "0"}
}

func (g *Gateway) status(number string) map[string]any {
	found := g.byNumber[number]
	if found == nil {
		return refusal(errorOrderNotFound, "No such order")
	}

	g.close(found)

	answer := map[string]any{
		"errorCode":             "0",
		"orderNumber":           found.number,
		"orderStatus":           found.status,
		"actionCode":            found.actionCode,
		"actionCodeDescription": found.action,
		"amount":                found.amount,
		"attributes":            []map[string]string{{"name": "mdOrder", "value": found.id}},
	}
	if stored, ok := cardOf(found.bindingID); ok {
		answer["cardAuthInfo"] = map[string]string{"maskedPan": stored.maskedPan}
		answer["bindingInfo"] = map[string]string{"bindingId": found.bindingID}
	}

	return answer
}

func (g *Gateway) refund(id string) map[string]any {
	found := g.open(id)
	if found == nil {
		return refusal(errorOrderNotFound, "No such order")
	}

	if found.status != statusDeposited {
		return refusal(errorWrongState, "Refund is impossible for current transaction state")
	}

	found.status = statusRefunded

	return map[string]any{"errorCode": "0"}
}

func (g *Gateway) unlink(bindingID string) map[string]any {
	if _, ok := cardOf(bindingID); !ok || g.unlinked[bindingID] {
		return refusal(errorBindingInactive, "Binding is not active")
	}

	g.unlinked[bindingID] = true

	return map[string]any{"errorCode": "0"}
}

// cardPage is the stand-in for JCC's card form: the three test cards, drawn as cards; a tap stores one.
func (g *Gateway) cardPage(w http.ResponseWriter, r *http.Request) {
	g.mu.Lock()
	found := g.open(r.URL.Query().Get("mdOrder"))
	g.mu.Unlock()

	if found == nil || !found.storesCard {
		http.Error(w, "no such card order", http.StatusNotFound)
		return
	}

	type offer struct {
		Kind, Number, Badge, Note string
		Icon                      template.HTML
	}

	content := struct {
		Order string
		Cards []offer
	}{Order: found.id}
	for _, offered := range cards {
		content.Cards = append(content.Cards, offer{Kind: offered.kind, Number: offered.number, Badge: offered.badge, Note: offered.note, Icon: offered.icon})
	}

	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	_ = cardTemplate.Execute(w, content)
}

func (g *Gateway) finishCard(w http.ResponseWriter, r *http.Request) {
	g.mu.Lock()
	found := g.open(r.FormValue("order"))

	// The button pressed is the kind of the card.
	chosen, known := cardOfKind(r.FormValue("answer"))
	if found != nil && found.storesCard && found.bindingID == "" && known {
		random := make([]byte, 8)
		_, _ = rand.Read(random)
		found.bindingID = bindingPrefix + chosen.kind + "-" + hex.EncodeToString(random)
	}
	g.mu.Unlock()

	g.sendBack(w, r, found)
}

// answerBank is the stand-in for the bank's 3-D Secure check: no page, one call. The customer app
// makes it when the payer confirms the payment there ("yes"), or refuses it ("no").
func (g *Gateway) answerBank(w http.ResponseWriter, r *http.Request) {
	g.mu.Lock()
	found := g.open(r.FormValue("order"))
	waits := found != nil && found.status == statusACS

	if waits {
		if r.FormValue("answer") == "yes" {
			found.status = statusDeposited
		} else {
			found.decline(-2011, "Declined by the cardholder's bank")
		}
	}
	g.mu.Unlock()

	switch {
	case found == nil:
		http.Error(w, "no such order", http.StatusNotFound)
	case !waits:
		// Answered already, or its time is over.
		http.Error(w, "the order does not wait for the bank", http.StatusConflict)
	default:
		w.WriteHeader(http.StatusNoContent)
	}
}

// sendBack sends the customer where the gateway does when it is done with them: the order's returnUrl.
func (g *Gateway) sendBack(w http.ResponseWriter, r *http.Request, found *order) {
	if found == nil || found.returnURL == "" {
		http.Error(w, "no such order", http.StatusNotFound)
		return
	}

	separator := "?"
	if strings.Contains(found.returnURL, "?") {
		separator = "&"
	}

	http.Redirect(w, r, found.returnURL+separator+"orderId="+url.QueryEscape(found.id), http.StatusSeeOther)
}

// open returns the order with the gateway's id, closed first when its time is over. The caller holds the lock.
func (g *Gateway) open(id string) *order {
	found := g.orders[id]
	if found != nil {
		g.close(found)
	}

	return found
}

// close declines an order nobody paid in its lifetime, as the gateway does.
func (g *Gateway) close(found *order) {
	unpaid := found.status == statusRegistered || found.status == statusACS
	if unpaid && !found.expires.IsZero() && g.now().After(found.expires) {
		found.decline(-2007, "Payment time limit has expired")
	}
}

// cardOf returns the test card behind a token; false for a token the stand-in never made.
func cardOf(bindingID string) (card, bool) {
	rest, made := strings.CutPrefix(bindingID, bindingPrefix)
	if !made {
		return card{}, false
	}

	kind, _, _ := strings.Cut(rest, "-")

	return cardOfKind(kind)
}

func cardOfKind(kind string) (card, bool) {
	for _, known := range cards {
		if known.kind == kind {
			return known, true
		}
	}

	return card{}, false
}

func (o *order) decline(code int, description string) {
	o.status, o.actionCode, o.action = statusDeclined, code, description
}

func refusal(code, message string) map[string]any {
	return map[string]any{"errorCode": code, "errorMessage": message}
}

// The card form: each test card is a button drawn as a bank card.
var cardTemplate = template.Must(template.New("card").Parse(`<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Add a card</title>
<style>
  body { font: 17px -apple-system, sans-serif; margin: 0; padding: 16px 20px 24px; background: #f2f5fa; color: #121416; text-align: center; }
  small { display: block; margin-bottom: 14px; color: #62666b; font-size: 13px; }
  h1 { margin: 0 0 4px; font-size: 28px; }
  p { margin: 0; color: #62666b; font-size: 15px; }
  form { max-width: 380px; margin: 0 auto; }
  .card { position: relative; display: block; box-sizing: border-box; width: 100%; aspect-ratio: 2; margin-top: 14px; padding: 18px 22px; border: 0; border-radius: 22px; background: linear-gradient(135deg, #171c26, #2c3447); color: #fff; font: inherit; text-align: left; box-shadow: 0 12px 28px rgba(16, 34, 44, .24); transition: transform .12s; -webkit-tap-highlight-color: transparent; }
  .card:active { transform: scale(.97); }
  .card.declined { background: linear-gradient(135deg, #3a1216, #8a1f1f); }
  .card.secure { background: linear-gradient(135deg, #14213d, #2540a8); }
  .brand { font-size: 18px; font-weight: 700; }
  .brand b { color: #ff7a33; }
  .badge { position: absolute; top: 18px; right: 18px; display: flex; align-items: center; gap: 6px; padding: 5px 11px 5px 8px; border-radius: 999px; background: rgba(255, 255, 255, .16); font-size: 13px; font-weight: 600; }
  .badge svg { width: 16px; height: 16px; fill: none; stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
  .chip { display: block; width: 42px; height: 30px; margin-top: 4%; border-radius: 7px; background: linear-gradient(135deg, #e6c878, #c9a34f); }
  .number { display: block; margin-top: 4%; font: 500 20px ui-monospace, Menlo, monospace; letter-spacing: .5px; white-space: nowrap; }
  .note { display: block; margin-top: 6px; font-size: 13px; opacity: .78; }
</style>
<small>JCC stand-in · local runs only · no real card or money</small>
<h1>Add a card</h1>
<p>Tap a test card. Nothing is charged now.</p>
<form method="post" action="/payment/standin/card">
  <input type="hidden" name="order" value="{{.Order}}">
  {{range .Cards}}<button class="card {{if eq .Kind "declined"}}declined{{else if eq .Kind "3ds"}}secure{{end}}" name="answer" value="{{.Kind}}">
    <span class="brand">Matia<b>Pay</b></span>
    <span class="badge"><svg viewBox="0 0 24 24" aria-hidden="true">{{.Icon}}</svg>{{.Badge}}</span>
    <span class="chip"></span>
    <span class="number">{{.Number}}</span>
    <span class="note">{{.Note}}</span>
  </button>
  {{end}}
</form>
</html>
`))
