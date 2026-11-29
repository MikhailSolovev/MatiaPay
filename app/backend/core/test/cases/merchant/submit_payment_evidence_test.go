package merchant

import (
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

const (
	// The models the face service reports.
	embeddingModel = "test/arcface"
	livenessModel  = "test/minifas"
	embeddingSize  = 512
)

// The gesture of the contract, as the decision record names it.
var gestureNames = map[merchantpaymentsv1.Gesture]domain.Gesture{
	merchantpaymentsv1.Gesture_GESTURE_THUMB_UP:    domain.GestureThumbUp,
	merchantpaymentsv1.Gesture_GESTURE_VICTORY:     domain.GestureVictory,
	merchantpaymentsv1.Gesture_GESTURE_OPEN_PALM:   domain.GestureOpenPalm,
	merchantpaymentsv1.Gesture_GESTURE_POINTING_UP: domain.GesturePointingUp,
}

type SubmitPaymentEvidenceTestSuite struct {
	base.Suite
}

func TestSubmitPaymentEvidenceSuite(t *testing.T) {
	suite.Run(t, new(SubmitPaymentEvidenceTestSuite))
}

// Every way the evidence fails declines the payment, and the merchant's phone learns only
// "not recognised" or "expired"; the check that failed stays in our decision record.
func (s *SubmitPaymentEvidenceTestSuite) TestSubmitPaymentEvidence_Declined() {
	// What the face service finds when a real person stands alone in front of the camera.
	payerFace := make([]float32, embeddingSize)
	payerFace[0] = 1
	liveFace := &facev1.Face{Embedding: payerFace, LivenessScore: proto.Float32(0.9), DepthScore: proto.Float32(0.8)}

	tests := []struct {
		name string
		// One thing wrong in an otherwise honest checkout.
		expired      bool
		wrongGesture bool
		noDepthMap   bool
		// faceResponse is the answer of the face service; nil when the decision must come without calling it.
		faceResponse *facev1.AnalyzeResponse
		wantReason   merchantpaymentsv1.DeclineReason
		wantCheck    domain.Check
	}{
		{
			name: "payer is not a customer",
			faceResponse: &facev1.AnalyzeResponse{
				Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{liveFace}}},
				EmbeddingModel: embeddingModel, LivenessModel: livenessModel,
			},
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:  domain.CheckMatch,
		},
		{
			name:       "evidence came too late",
			expired:    true,
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_EXPIRED,
			wantCheck:  domain.CheckExpiry,
		},
		{
			name:         "wrong gesture",
			wrongGesture: true,
			wantReason:   merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:    domain.CheckGesture,
		},
		{
			name:       "no depth map",
			noDepthMap: true,
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:  domain.CheckDepth,
		},
		{
			name: "nobody in the frame",
			faceResponse: &facev1.AnalyzeResponse{
				Results:        []*facev1.ImageResult{{}},
				EmbeddingModel: embeddingModel, LivenessModel: livenessModel,
			},
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:  domain.CheckFace,
		},
		{
			name: "two people in the frame",
			faceResponse: &facev1.AnalyzeResponse{
				Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{liveFace, liveFace}}},
				EmbeddingModel: embeddingModel, LivenessModel: livenessModel,
			},
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:  domain.CheckFace,
		},
		{
			name: "a photo of a face",
			faceResponse: &facev1.AnalyzeResponse{
				Results: []*facev1.ImageResult{{Faces: []*facev1.Face{
					{Embedding: payerFace, LivenessScore: proto.Float32(0.49), DepthScore: proto.Float32(0.8)},
				}}},
				EmbeddingModel: embeddingModel, LivenessModel: livenessModel,
			},
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:  domain.CheckLiveness,
		},
		{
			name: "a flat face",
			faceResponse: &facev1.AnalyzeResponse{
				Results: []*facev1.ImageResult{{Faces: []*facev1.Face{
					{Embedding: payerFace, LivenessScore: proto.Float32(0.9), DepthScore: proto.Float32(0.49)},
				}}},
				EmbeddingModel: embeddingModel, LivenessModel: livenessModel,
			},
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:  domain.CheckDepth,
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment of €12.50 that waits for the payer.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			if tt.expired {
				_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(),
					bson.M{"$set": bson.M{"expiresAt": time.Now().Add(-time.Millisecond)}})
				s.Require().NoError(err)
			}

			// And a payer who shows the asked gesture; the app picks the best face frame, with its depth map.
			evidence := &merchantpaymentsv1.PaymentEvidence{
				Frames: []*merchantpaymentsv1.Frame{
					{Jpeg: []byte("best face frame"), Depth: &commonv1.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}}},
					{Jpeg: []byte("gesture frame")},
				},
				Gesture:      started.GetGesture(),
				GestureScore: 0.9,
			}
			if tt.wrongGesture {
				evidence.Gesture = started.GetGesture()%4 + 1
			}

			if tt.noDepthMap {
				evidence.Frames[0].Depth = nil
			}

			// And a face service that is asked about the best face frame alone, with liveness.
			if tt.faceResponse != nil {
				s.FaceExternalClient.EXPECT().
					Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
						return proto.Equal(&facev1.AnalyzeRequest{
							Images: []*facev1.Image{{
								Data: []byte("best face frame"), Depth: &commonv1.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}},
							}},
							CheckLiveness: true,
						}, request)
					})).
					Return(tt.faceResponse, nil).Once()
			}

			request := &merchantpaymentsv1.SubmitPaymentEvidenceRequest{PaymentId: started.GetPayment().GetId(), Evidence: evidence}

			// When the app sends the evidence.
			got, err := s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, request)

			// Then the payment is declined, with a reason that does not tell which check failed.
			want := proto.CloneOf(started.GetPayment())
			want.Status = commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED
			want.DeclineReason = tt.wantReason

			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.SubmitPaymentEvidenceResponse{Payment: want}, got)

			// And our decision record names the check.
			var attempt domain.Attempt

			err = s.DB.Collection("payment_attempts").
				FindOne(s.Ctx, bson.M{"paymentId": started.GetPayment().GetId()}).Decode(&attempt)
			s.Require().NoError(err)
			s.Require().Equal(tt.wantCheck, attempt.FailedCheck)

			// And the decision is final: the same call again gets the same payment, and nobody looks at the evidence.
			got, err = s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, request)
			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.SubmitPaymentEvidenceResponse{Payment: want}, got)
		})
	}
}

// With an enrolled customer the search runs on a real vector index, and a sure match goes to
// the acquirer.
func (s *SubmitPaymentEvidenceTestSuite) TestSubmitPaymentEvidence_EnrolledCustomer() {
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1
	// Cosine similarity 0 with Anna's face.
	strangerFace := make([]float32, embeddingSize)
	strangerFace[1] = 1

	liveness, depth := float32(0.9), float32(0.8)

	tests := []struct {
		name        string
		payerFace   []float32
		amountMinor int64
		// cardLinked: Anna linked a card, so the acquirer has a binding for her.
		cardLinked bool
		// The acquirer's answer to each call; "" when the call must not be made.
		registerAnswer string
		chargeAnswer   string
		statusAnswer   string
		// The payment after the call. wantName: the merchant sees who pays once a charge started.
		wantStatus commonv1.PaymentStatus
		wantReason merchantpaymentsv1.DeclineReason
		wantName   string
		// The decision record.
		wantScore   float32
		wantOutcome domain.Outcome
		wantCheck   domain.Check
	}{
		{
			name:           "Anna pays with her face",
			payerFace:      annaFace,
			amountMinor:    1250,
			cardLinked:     true,
			registerAnswer: `{"orderId":"order-1","formUrl":"https://jcc.test/payment/form?mdOrder=order-1"}`,
			chargeAnswer:   `{"redirect":"https://jcc.test/payment/finish?orderId=order-1","info":"Your order is proceeded","errorCode":0}`,
			statusAnswer:   `{"errorCode":"0","errorMessage":"Success","orderStatus":2,"actionCode":0}`,
			wantStatus:     commonv1.PaymentStatus_PAYMENT_STATUS_PAID,
			wantName:       "Anna E.",
			wantScore:      1,
			wantOutcome:    domain.OutcomeApprove,
		},
		{
			name:           "the bank declines Anna's card",
			payerFace:      annaFace,
			amountMinor:    1250,
			cardLinked:     true,
			registerAnswer: `{"orderId":"order-1"}`,
			chargeAnswer:   `{"info":"Operation declined","errorCode":0}`,
			statusAnswer:   `{"errorCode":"0","orderStatus":6,"actionCode":116,"actionCodeDescription":"Not enough money"}`,
			wantStatus:     commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:     merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
			wantName:       "Anna E.",
			wantScore:      1,
			wantOutcome:    domain.OutcomeApprove,
		},
		{
			name:           "the bank asks Anna for 3-D Secure: the payment waits until she passes it on her own phone",
			payerFace:      annaFace,
			amountMinor:    1250,
			cardLinked:     true,
			registerAnswer: `{"orderId":"order-1"}`,
			chargeAnswer:   `{"errorCode":0,"acsUrl":"https://acs.test/start","paReq":"eJxV","termUrl":"https://jcc.test/finish3ds"}`,
			// Read by the merchant's later poll, not by the evidence call: she has not passed it yet.
			statusAnswer: `{"errorCode":"0","orderStatus":5,"attributes":[{"name":"mdOrder","value":"order-1"}]}`,
			wantStatus:   commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION,
			wantName:     "Anna E.",
			wantScore:    1,
			wantOutcome:  domain.OutcomeApprove,
		},
		{
			name:        "Anna has no card linked",
			payerFace:   annaFace,
			amountMinor: 1250,
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
			wantScore:   1,
			wantOutcome: domain.OutcomeApprove,
			wantCheck:   domain.CheckCard,
		},
		{
			name:        "an amount over the face-only limit waits for Anna's confirmation on her own phone",
			payerFace:   annaFace,
			amountMinor: 5001,
			cardLinked:  true,
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION,
			wantScore:   1,
			wantOutcome: domain.OutcomeStepUp,
		},
		{
			name:        "an amount over the face-only limit, and Anna has no card to confirm a charge of",
			payerFace:   annaFace,
			amountMinor: 5001,
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
			wantScore:   1,
			wantOutcome: domain.OutcomeStepUp,
			wantCheck:   domain.CheckCard,
		},
		{
			name:        "the payer looks like nobody enrolled",
			payerFace:   strangerFace,
			amountMinor: 1250,
			cardLinked:  true,
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantScore:   0,
			wantOutcome: domain.OutcomeDecline,
			wantCheck:   domain.CheckMatch,
		},
	}

	// Given Anna, an enrolled customer: her name and her face template are stored, as enrolment
	// leaves them. Set straight in the database, to keep this test about the payment: enrolment
	// has its own tests in test/cases/customer.
	anna := bson.NewObjectID()
	faceTemplates := s.DB.Collection("face_templates")

	_, err := s.DB.Collection("customers").InsertOne(s.Ctx, bson.M{"_id": anna, "displayName": "Anna E."})
	s.Require().NoError(err)

	_, err = faceTemplates.InsertOne(s.Ctx, bson.M{
		"userId": anna, "embedding": annaFace, "model": embeddingModel, "status": "active", "createdAt": time.Now(),
	})
	s.Require().NoError(err)

	// The vector index, which the service made at its start, follows the collection with a
	// delay: wait until a search finds Anna.
	s.Require().Eventually(func() bool {
		found, searchErr := faceTemplates.Aggregate(s.Ctx, bson.A{bson.M{"$vectorSearch": bson.M{
			"index": "face_vector", "path": "embedding", "queryVector": annaFace, "numCandidates": 10, "limit": 1,
		}}})

		return searchErr == nil && found.Next(s.Ctx)
	}, base.DefaultTestTimeout, 200*time.Millisecond, "the vector index never showed the template")

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given Anna's card, linked at the acquirer or not, as card linking will leave it.
			_, err := s.DB.Collection("cards").DeleteMany(s.Ctx, bson.M{"userId": anna})
			s.Require().NoError(err)

			if tt.cardLinked {
				_, err = s.DB.Collection("cards").InsertOne(s.Ctx, bson.M{"userId": anna, "bindingId": "binding-anna", "status": "active"})
				s.Require().NoError(err)
			}

			// And a payment that waits for the payer.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: tt.amountMinor, Currency: "EUR"}})
			s.Require().NoError(err)

			// And a payer who shows the asked gesture; the app picks the best face frame, with its depth map.
			evidence := &merchantpaymentsv1.PaymentEvidence{
				Frames: []*merchantpaymentsv1.Frame{
					{Jpeg: []byte("best face frame"), Depth: &commonv1.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}}},
					{Jpeg: []byte("gesture frame")},
				},
				Gesture:      started.GetGesture(),
				GestureScore: 0.9,
			}

			// And a face service that finds one live person in that frame.
			s.FaceExternalClient.EXPECT().
				Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
					return proto.Equal(&facev1.AnalyzeRequest{
						Images: []*facev1.Image{{
							Data: []byte("best face frame"), Depth: &commonv1.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}},
						}},
						CheckLiveness: true,
					}, request)
				})).
				Return(&facev1.AnalyzeResponse{
					Results: []*facev1.ImageResult{{Faces: []*facev1.Face{
						{Embedding: tt.payerFace, LivenessScore: &liveness, DepthScore: &depth},
					}}},
					EmbeddingModel: embeddingModel,
					LivenessModel:  livenessModel,
				}, nil).Once()

			// And an acquirer that gets exactly these calls, in JCC's own format: register the
			// order under the payment's id, charge Anna's stored card, read the order's status.
			if tt.registerAnswer != "" {
				s.JCCExternalClient.EXPECT().
					Do(mock.MatchedBy(func(request *http.Request) bool {
						body, _ := request.GetBody()
						form, _ := io.ReadAll(body)

						return request.URL.String() == base.JCCURL+"/register.do" && string(form) == url.Values{
							"userName": {base.JCCUsername}, "password": {base.JCCPassword},
							"orderNumber": {started.GetPayment().GetId()}, "amount": {strconv.FormatInt(tt.amountMinor, 10)}, "currency": {"978"},
							"clientId": {anna.Hex()}, "returnUrl": {"https://matiapay.invalid/"}, "sessionTimeoutSecs": {"120"},
						}.Encode()
					})).
					Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.registerAnswer))}, nil).Once()
			}

			if tt.chargeAnswer != "" {
				s.JCCExternalClient.EXPECT().
					Do(mock.MatchedBy(func(request *http.Request) bool {
						body, _ := request.GetBody()
						form, _ := io.ReadAll(body)

						return request.URL.String() == base.JCCURL+"/paymentOrderBinding.do" && string(form) == url.Values{
							"userName": {base.JCCUsername}, "password": {base.JCCPassword},
							"mdOrder": {"order-1"}, "bindingId": {"binding-anna"}, "tii": {"F"},
						}.Encode()
					})).
					Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.chargeAnswer))}, nil).Once()
			}

			if tt.statusAnswer != "" {
				s.JCCExternalClient.EXPECT().
					Do(mock.MatchedBy(func(request *http.Request) bool {
						body, _ := request.GetBody()
						form, _ := io.ReadAll(body)

						return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do" && string(form) == url.Values{
							"userName": {base.JCCUsername}, "password": {base.JCCPassword},
							"orderNumber": {started.GetPayment().GetId()},
						}.Encode()
					})).
					Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.statusAnswer))}, nil).Once()
			}

			// When the app sends the evidence.
			got, err := s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
				PaymentId: started.GetPayment().GetId(), Evidence: evidence,
			})

			// Then the merchant sees the payment paid, waiting for Anna's own phone, or declined
			// with a reason that tells only "the face" or "the card".
			want := proto.CloneOf(started.GetPayment())
			want.Status = tt.wantStatus
			want.DeclineReason = tt.wantReason
			want.CustomerDisplayName = tt.wantName

			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.SubmitPaymentEvidenceResponse{Payment: want}, got)

			// And the decision record says how close the payer's face is to Anna's, and what was decided.
			var attempt domain.Attempt

			err = s.DB.Collection("payment_attempts").
				FindOne(s.Ctx, bson.M{"paymentId": started.GetPayment().GetId()}).Decode(&attempt)
			s.Require().NoError(err)
			s.Require().WithinDuration(time.Now(), attempt.CreatedAt, time.Minute)
			attempt.CreatedAt = time.Time{}

			s.Require().Equal(domain.Attempt{
				PaymentID:      started.GetPayment().GetId(),
				MerchantID:     base.MerchantID,
				Amount:         domain.Money{AmountMinor: tt.amountMinor, Currency: "EUR"},
				GestureAsked:   gestureNames[started.GetGesture()],
				GestureSeen:    gestureNames[started.GetGesture()],
				GestureScore:   0.9,
				LivenessScore:  &liveness,
				DepthScore:     &depth,
				Candidates:     []domain.Candidate{{UserID: anna.Hex(), Score: tt.wantScore}},
				EmbeddingModel: embeddingModel,
				LivenessModel:  livenessModel,
				Outcome:        tt.wantOutcome,
				FailedCheck:    tt.wantCheck,
			}, attempt)

			// And the payment stays that way when the merchant asks for it later.
			later, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})
			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: want}, later)
		})
	}
}

// A call that started a charge may never learn how it went: a timeout, a crash. The payment is
// then settled by asking the acquirer, never by looking at evidence again.
func (s *SubmitPaymentEvidenceTestSuite) TestSubmitPaymentEvidence_ChargeStartedBefore() {
	evidence := &merchantpaymentsv1.PaymentEvidence{
		Frames:  []*merchantpaymentsv1.Frame{{Jpeg: []byte("best face frame")}, {Jpeg: []byte("gesture frame")}},
		Gesture: merchantpaymentsv1.Gesture_GESTURE_VICTORY,
	}

	tests := []struct {
		name         string
		statusAnswer string
		wantCode     codes.Code
		// The stored payment after the call.
		wantStatus domain.PaymentStatus
	}{
		{
			name:         "the card was charged",
			statusAnswer: `{"errorCode":"0","orderStatus":2,"actionCode":0}`,
			wantCode:     codes.OK,
			wantStatus:   domain.PaymentStatusPaid,
		},
		{
			name:         "the acquirer has no answer yet",
			statusAnswer: `{"errorCode":"0","orderStatus":7}`,
			wantCode:     codes.Unavailable,
			wantStatus:   domain.PaymentStatusAwaitingEvidence,
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment whose charge was started long after its evidence expired.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(), bson.M{"$set": bson.M{
				"customerId": bson.NewObjectID().Hex(), "chargeStartedAt": time.Now(), "expiresAt": time.Now().Add(-time.Hour),
			}})
			s.Require().NoError(err)

			// And an acquirer that is asked about the order, and nothing else.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do"
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.statusAnswer))}, nil).Once()

			// When the app sends evidence for the payment again.
			_, err = s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
				PaymentId: started.GetPayment().GetId(), Evidence: evidence,
			})

			// Then the payment ends where the acquirer says, not declined as expired.
			s.Require().Equal(tt.wantCode, status.Code(err), err)

			var payment domain.Payment

			err = s.DB.Collection("payments").FindOne(s.Ctx, bson.M{"_id": started.GetPayment().GetId()}).Decode(&payment)
			s.Require().NoError(err)
			s.Require().Equal(tt.wantStatus, payment.Status)
		})
	}
}

// Evidence that breaks its contract is the app's mistake: no payment is looked up or declined.
func (s *SubmitPaymentEvidenceTestSuite) TestSubmitPaymentEvidence_InvalidEvidence() {
	tests := []struct {
		name     string
		evidence *merchantpaymentsv1.PaymentEvidence
	}{
		{"one frame, when two are the least", &merchantpaymentsv1.PaymentEvidence{
			Frames:  []*merchantpaymentsv1.Frame{{Jpeg: []byte("best face frame")}},
			Gesture: merchantpaymentsv1.Gesture_GESTURE_VICTORY,
		}},
		{"a gesture the contract does not know", &merchantpaymentsv1.PaymentEvidence{
			Frames:  []*merchantpaymentsv1.Frame{{Jpeg: []byte("best face frame")}, {Jpeg: []byte("gesture frame")}},
			Gesture: 99,
		}},
		{"no evidence", nil},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given evidence that breaks the rules of its contract.

			// When the app sends it.
			_, submitErr := s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
				PaymentId: "MP-7Q4K-2291", Evidence: tt.evidence,
			})

			// Then it is refused as a bad request.
			s.Require().Equal(codes.InvalidArgument, status.Code(submitErr), submitErr)
		})
	}
}
