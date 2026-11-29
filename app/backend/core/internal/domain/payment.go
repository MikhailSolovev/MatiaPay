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
	// ExpiresAt: evidence that arrives later is declined.
	ExpiresAt time.Time `bson:"expiresAt"`
	CreatedAt time.Time `bson:"createdAt"`
	// CustomerID is the recognised customer whose card is charged. ChargeStartedAt is set
	// right before the acquirer is called: from then on only the acquirer knows whether money
	// moved, and no later call may decide the payment by itself.
	CustomerID      string    `bson:"customerId,omitempty"`
	ChargeStartedAt time.Time `bson:"chargeStartedAt,omitempty"`
	// CustomerDisplayName is the customer's name as the merchant sees it, e.g. "Anna K.". Set
	// with ChargeStartedAt, not before: a payment that waits for the payer's confirmation is
	// only probably theirs, and a probable match must not show a customer's name to a stranger.
	CustomerDisplayName string `bson:"customerDisplayName,omitempty"`
	// ConfirmBy is set when the payment waits for the payer's confirmation on their own phone:
	// one that comes later is not taken, and the payment is declined.
	ConfirmBy time.Time `bson:"confirmBy,omitempty"`
	// ThreeDSOrderID is the acquirer's id of the order, set when the payer's bank asks for
	// 3-D Secure: the payer passes it in their own app, which opens the acquirer's SDK with this id.
	ThreeDSOrderID string `bson:"threeDSOrderId,omitempty"`
}

// ChargeInFlight tells whether the charge was started and nobody noted how it ended.
func (p *Payment) ChargeInFlight() bool {
	waits := p.Status == PaymentStatusAwaitingEvidence || p.Status == PaymentStatusAwaitingConfirmation

	return waits && !p.ChargeStartedAt.IsZero()
}

// AwaitsThreeDS tells whether the payment waits for the payer to pass their bank's 3-D Secure.
func (p *Payment) AwaitsThreeDS() bool {
	return p.Status == PaymentStatusAwaitingConfirmation && p.ThreeDSOrderID != ""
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

// Charge is what the acquirer says about the charge of an order.
type Charge struct {
	State ChargeState
	// OrderID is the acquirer's own id of the order, set when the state is
	// ChargeNeedsConfirmation: the payer passes 3-D Secure with it.
	OrderID string
}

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
	Frames       []Frame
	Gesture      Gesture
	GestureScore float32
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
	// Size is the area of the face in the frame, in pixels.
	Size float32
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
