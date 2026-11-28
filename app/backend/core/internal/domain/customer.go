package domain

import "time"

// StepStatus is how far a step of enrolment got. The zero value is "not started".
type StepStatus string

const (
	StepNotStarted StepStatus = ""
	StepAccepted   StepStatus = "accepted"
	// StepInReview: possibly a second account of the same person; a person checks it.
	StepInReview StepStatus = "in_review"
	// StepRejected: the customer may try again.
	StepRejected StepStatus = "rejected"
)

type ConsentPurpose string

const (
	ConsentFaceData       ConsentPurpose = "face_data"
	ConsentGovernmentID   ConsentPurpose = "government_id"
	ConsentEnrolmentPhoto ConsentPurpose = "enrolment_photo"
)

// Consent is the customer's agreement to what enrolment collects.
type Consent struct {
	Purposes []ConsentPurpose `bson:"purposes"`
	// TextVersion is the version of the consent text the customer saw.
	TextVersion string    `bson:"textVersion"`
	GivenAt     time.Time `bson:"givenAt"`
}

// Customer is a person who pays by face, and how far their enrolment got.
type Customer struct {
	Consent *Consent `bson:"consent,omitempty"`
	// DisplayName is from the ID document, e.g. "Anna K.".
	DisplayName string     `bson:"displayName,omitempty"`
	IDDocument  StepStatus `bson:"idDocument,omitempty"`
	Face        StepStatus `bson:"face,omitempty"`
	// IDPhoto is the face on the accepted ID document: the selfie must match it.
	IDPhoto *FaceTemplate `bson:"idPhoto,omitempty"`
}

// Enrolled tells whether the ID and the face are accepted: only a card is missing for face pay.
func (c *Customer) Enrolled() bool {
	return c.IDDocument == StepAccepted && c.Face == StepAccepted
}

// FaceTemplate is a face as the model sees it.
type FaceTemplate struct {
	// Embedding is L2-normalised: the dot product of two is their cosine similarity.
	Embedding []float32 `bson:"embedding"`
	// Model made the embedding; templates of different models are not comparable.
	Model string `bson:"model"`
}

type CardStatus string

const (
	// CardPending: the customer was sent to the acquirer's card form and has not come back yet.
	CardPending CardStatus = "pending"
	CardActive  CardStatus = "active"
)

// Card is the card face payments are charged to. We never hold its number, only the
// acquirer's token for it.
type Card struct {
	Status CardStatus `bson:"status"`
	// LinkOrder is the number of the acquirer's order the card is linked with.
	LinkOrder string `bson:"linkOrder,omitempty"`
	// BindingID is the acquirer's token of the card. Set when the card is active.
	BindingID string `bson:"bindingId,omitempty"`
	// MaskedNumber is as the acquirer returns it, e.g. "411111**1111".
	MaskedNumber string `bson:"maskedNumber,omitempty"`
}
