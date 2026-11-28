package domain

import "time"

type PaymentStatus string

const (
	PaymentStatusAwaitingEvidence     PaymentStatus = "awaiting_evidence"
	PaymentStatusAwaitingConfirmation PaymentStatus = "awaiting_confirmation"
	PaymentStatusPaid                 PaymentStatus = "paid"
	PaymentStatusDeclined             PaymentStatus = "declined"
	PaymentStatusRefunded             PaymentStatus = "refunded"
)

type DeclineReason string

const (
	DeclineReasonNotRecognised   DeclineReason = "not_recognised"
	DeclineReasonExpired         DeclineReason = "expired"
	DeclineReasonRejectedByPayer DeclineReason = "rejected_by_payer"
	DeclineReasonCardDeclined    DeclineReason = "card_declined"
)

type Gesture string

const (
	GestureThumbUp    Gesture = "thumb_up"
	GestureVictory    Gesture = "victory"
	GestureOpenPalm   Gesture = "open_palm"
	GesturePointingUp Gesture = "pointing_up"
)

// CurrencyEUR is the only currency the acquirer settles in.
const CurrencyEUR = "EUR"

// Money in minor units: AmountMinor 1250 with Currency "EUR" is €12.50.
type Money struct {
	AmountMinor int64  `bson:"amountMinor"`
	Currency    string `bson:"currency"`
}

type Payment struct {
	// ID is shown to people, e.g. "MP-7Q4K-2291".
	ID            string        `bson:"_id"`
	MerchantID    string        `bson:"merchantId"`
	Amount        Money         `bson:"amount"`
	Status        PaymentStatus `bson:"status"`
	DeclineReason DeclineReason `bson:"declineReason,omitempty"`
	// Gesture is the one the payer must show.
	Gesture Gesture `bson:"gesture"`
	// Nonce is the one-time value the evidence assertion is signed over.
	Nonce []byte `bson:"nonce"`
	// ExpiresAt: evidence that arrives later is declined.
	ExpiresAt time.Time `bson:"expiresAt"`
	CreatedAt time.Time `bson:"createdAt"`
	// CustomerID is the recognised customer whose card is charged. It is set, with
	// ChargeStartedAt, right before the acquirer is called: from then on only the acquirer
	// knows whether money moved, and no later call may decide the payment by itself.
	CustomerID      string    `bson:"customerId,omitempty"`
	ChargeStartedAt time.Time `bson:"chargeStartedAt,omitempty"`
}

// Order is a card payment at the acquirer.
type Order struct {
	// Number is our payment id. The acquirer takes one order per number, so a payment is never charged twice.
	Number string
	Amount Money
	// CustomerID and BindingID name the customer and their stored card at the acquirer.
	CustomerID string
	BindingID  string
}

// ChargeState is what the acquirer says about an order.
type ChargeState string

const (
	ChargePaid     ChargeState = "paid"
	ChargeDeclined ChargeState = "declined"
	// ChargeNeedsConfirmation: the bank asks the payer for 3-D Secure.
	ChargeNeedsConfirmation ChargeState = "needs_confirmation"
	// ChargePending: the acquirer has the order and no final answer yet.
	ChargePending ChargeState = "pending"
)

// Evidence is what the merchant app sends to prove the payer is there and agrees.
type Evidence struct {
	// Raw is the serialized evidence, exactly the bytes the app signed.
	Raw          []byte
	Frames       []Frame
	Gesture      Gesture
	GestureScore float32
	// KeyID and Assertion are the App Attest proof that Raw comes from a registered device.
	KeyID     string
	Assertion []byte
}

type Frame struct {
	JPEG  []byte
	Depth *DepthMap
}

// DepthMap is the TrueDepth map of a frame: Width * Height float16 values, depth in metres.
type DepthMap struct {
	Width  uint32
	Height uint32
	Data   []byte
}

// FaceAnalysis is what the face service found in one frame.
type FaceAnalysis struct {
	Faces          []Face
	EmbeddingModel string
	LivenessModel  string
}

type Face struct {
	// Embedding is L2-normalised: the dot product of two is their cosine similarity.
	Embedding []float32
	// LivenessScore and DepthScore are 0..1, nil when the face service did not compute them.
	LivenessScore *float32
	DepthScore    *float32
}

// Candidate is an enrolled customer whose face is close to the payer's.
type Candidate struct {
	UserID string `bson:"userId"`
	// Score is the cosine similarity of the two faces.
	Score float32 `bson:"score"`
}

type Outcome string

const (
	OutcomeApprove Outcome = "approve"
	OutcomeStepUp  Outcome = "step_up"
	OutcomeDecline Outcome = "decline"
)

// Check is a step of the payment decision; a declined attempt names the one that failed.
type Check string

const (
	CheckExpiry   Check = "expiry"
	CheckDevice   Check = "device"
	CheckGesture  Check = "gesture"
	CheckFace     Check = "face"
	CheckLiveness Check = "liveness"
	CheckDepth    Check = "depth"
	CheckMatch    Check = "match"
	// CheckCard: the recognised customer has no card to charge.
	CheckCard Check = "card"
)

// Attempt is the record of one payment decision, kept for disputes and fraud review
// (product decision 0004). It holds scores and ids, never frames or embeddings.
type Attempt struct {
	PaymentID      string      `bson:"paymentId"`
	MerchantID     string      `bson:"merchantId"`
	KeyID          string      `bson:"keyId"`
	Amount         Money       `bson:"amount"`
	GestureAsked   Gesture     `bson:"gestureAsked"`
	GestureSeen    Gesture     `bson:"gestureSeen"`
	GestureScore   float32     `bson:"gestureScore"`
	LivenessScore  *float32    `bson:"livenessScore,omitempty"`
	DepthScore     *float32    `bson:"depthScore,omitempty"`
	Candidates     []Candidate `bson:"candidates,omitempty"`
	EmbeddingModel string      `bson:"embeddingModel,omitempty"`
	LivenessModel  string      `bson:"livenessModel,omitempty"`
	Outcome        Outcome     `bson:"outcome"`
	// FailedCheck is the check that stopped the payment; empty when none did.
	FailedCheck Check     `bson:"failedCheck,omitempty"`
	CreatedAt   time.Time `bson:"createdAt"`
}
