package merchant

import (
	"crypto/sha256"
	"slices"
	"testing"
	"time"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.mongodb.org/mongo-driver/v2/mongo/options"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	merchantdevicev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/device/v1"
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
		expired               bool
		deviceNotRegistered   bool
		deviceOfOtherMerchant bool
		// signedNonce is what the evidence is signed over with, instead of the payment's nonce.
		signedNonce  []byte
		counterUsed  bool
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
			name:                "device is not registered",
			deviceNotRegistered: true,
			wantReason:          merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:           domain.CheckDevice,
		},
		{
			name:                  "device of another merchant",
			deviceOfOtherMerchant: true,
			wantReason:            merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:             domain.CheckDevice,
		},
		{
			name:        "evidence signed for another payment",
			signedNonce: []byte("nonce of another payment"),
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:   domain.CheckDevice,
		},
		{
			name:        "assertion counter did not grow",
			counterUsed: true,
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantCheck:   domain.CheckDevice,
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
			// Given a merchant with an iPhone registered with App Attest.
			device := s.Apple.NewDevice(base.AppID)

			if !tt.deviceNotRegistered {
				deviceClient := s.MerchantDeviceGRPCClient
				if tt.deviceOfOtherMerchant {
					deviceClient = merchantdevicev1.NewDeviceServiceClient(s.Dial(base.OtherMerchantToken))
				}

				registration, err := deviceClient.StartDeviceRegistration(s.Ctx, &merchantdevicev1.StartDeviceRegistrationRequest{})
				s.Require().NoError(err)

				challengeHash := sha256.Sum256(registration.GetChallenge())

				_, err = deviceClient.RegisterDevice(s.Ctx, &merchantdevicev1.RegisterDeviceRequest{
					Challenge: registration.GetChallenge(), KeyId: device.KeyID, Attestation: device.Attest(challengeHash[:]),
				})
				s.Require().NoError(err)
			}

			if tt.counterUsed {
				// The device's next assertion has counter 1, and now the service has seen 1 already.
				_, err := s.DB.Collection("merchant_devices").UpdateByID(s.Ctx, device.KeyID,
					bson.M{"$set": bson.M{"counter": 1}})
				s.Require().NoError(err)
			}

			// And a payment of €12.50 that waits for the payer.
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

			evidenceBytes, err := proto.Marshal(evidence)
			s.Require().NoError(err)

			nonce := started.GetNonce()
			if tt.signedNonce != nil {
				nonce = tt.signedNonce
			}

			clientDataHash := sha256.Sum256(append(slices.Clone(nonce), evidenceBytes...))
			request := &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
				PaymentId: started.GetPayment().GetId(),
				Evidence:  evidenceBytes,
				KeyId:     device.KeyID,
				Assertion: device.Assert(clientDataHash[:]),
			}

			// When the app signs SHA-256(nonce || evidence) with the device's key and sends the evidence.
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

// With an enrolled customer the search runs on a real vector index.
func (s *SubmitPaymentEvidenceTestSuite) TestSubmitPaymentEvidence_EnrolledCustomer() {
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1
	// Cosine similarity 0 with Anna's face.
	strangerFace := make([]float32, embeddingSize)
	strangerFace[1] = 1

	liveness, depth := float32(0.9), float32(0.8)

	tests := []struct {
		name      string
		payerFace []float32
		wantCode  codes.Code
		// The payment after the call.
		wantStatus commonv1.PaymentStatus
		wantReason merchantpaymentsv1.DeclineReason
		// The decision record.
		wantScore   float32
		wantOutcome domain.Outcome
		wantCheck   domain.Check
	}{
		{
			name:      "the payer is Anna: charging her card is not built yet",
			payerFace: annaFace,
			wantCode:  codes.Unimplemented,
			// Nothing was charged, so the payment still waits.
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_EVIDENCE,
			wantScore:   1,
			wantOutcome: domain.OutcomeApprove,
		},
		{
			name:        "the payer looks like nobody enrolled",
			payerFace:   strangerFace,
			wantCode:    codes.OK,
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
			wantScore:   0,
			wantOutcome: domain.OutcomeDecline,
			wantCheck:   domain.CheckMatch,
		},
	}

	// Given Anna, an enrolled customer: her face template is stored and the vector index
	// exists, as enrolment will leave them.
	anna := bson.NewObjectID()
	faceTemplates := s.DB.Collection("face_templates")

	_, err := faceTemplates.InsertOne(s.Ctx, bson.M{
		"userId": anna, "embedding": annaFace, "model": embeddingModel, "status": "active", "createdAt": time.Now(),
	})
	s.Require().NoError(err)

	_, err = faceTemplates.SearchIndexes().CreateOne(s.Ctx, mongo.SearchIndexModel{
		Definition: bson.M{"fields": bson.A{
			bson.M{"type": "vector", "path": "embedding", "numDimensions": embeddingSize, "similarity": "cosine"},
			bson.M{"type": "filter", "path": "model"},
			bson.M{"type": "filter", "path": "status"},
		}},
		Options: options.SearchIndexes().SetName("face_vector").SetType("vectorSearch"),
	})
	s.Require().NoError(err)

	// The index follows the collection with a delay: wait until a search finds Anna.
	s.Require().Eventually(func() bool {
		found, searchErr := faceTemplates.Aggregate(s.Ctx, bson.A{bson.M{"$vectorSearch": bson.M{
			"index": "face_vector", "path": "embedding", "queryVector": annaFace, "numCandidates": 10, "limit": 1,
		}}})

		return searchErr == nil && found.Next(s.Ctx)
	}, base.DefaultTestTimeout, 200*time.Millisecond, "the vector index never showed the template")

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a merchant with an iPhone registered with App Attest.
			device := s.Apple.NewDevice(base.AppID)

			registration, err := s.MerchantDeviceGRPCClient.StartDeviceRegistration(s.Ctx, &merchantdevicev1.StartDeviceRegistrationRequest{})
			s.Require().NoError(err)

			challengeHash := sha256.Sum256(registration.GetChallenge())

			_, err = s.MerchantDeviceGRPCClient.RegisterDevice(s.Ctx, &merchantdevicev1.RegisterDeviceRequest{
				Challenge: registration.GetChallenge(), KeyId: device.KeyID, Attestation: device.Attest(challengeHash[:]),
			})
			s.Require().NoError(err)

			// And a payment of €12.50 that waits for the payer.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
			s.Require().NoError(err)

			// And a payer who shows the asked gesture; the app picks the best face frame, with its depth map.
			evidenceBytes, err := proto.Marshal(&merchantpaymentsv1.PaymentEvidence{
				Frames: []*merchantpaymentsv1.Frame{
					{Jpeg: []byte("best face frame"), Depth: &commonv1.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}}},
					{Jpeg: []byte("gesture frame")},
				},
				Gesture:      started.GetGesture(),
				GestureScore: 0.9,
			})
			s.Require().NoError(err)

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

			clientDataHash := sha256.Sum256(append(slices.Clone(started.GetNonce()), evidenceBytes...))

			// When the app signs SHA-256(nonce || evidence) with the device's key and sends the evidence.
			_, err = s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
				PaymentId: started.GetPayment().GetId(),
				Evidence:  evidenceBytes,
				KeyId:     device.KeyID,
				Assertion: device.Assert(clientDataHash[:]),
			})

			// Then the answer depends on who the payer is.
			s.Require().Equal(tt.wantCode, status.Code(err), err)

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
				KeyID:          device.KeyID,
				Amount:         domain.Money{AmountMinor: 1250, Currency: "EUR"},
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

			// And the merchant sees the payment in the state the decision left it.
			want := proto.CloneOf(started.GetPayment())
			want.Status = tt.wantStatus
			want.DeclineReason = tt.wantReason

			got, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})
			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: want}, got)
		})
	}
}

// Evidence that breaks its contract is the app's mistake: no payment is looked up or declined.
func (s *SubmitPaymentEvidenceTestSuite) TestSubmitPaymentEvidence_InvalidEvidence() {
	oneFrame, err := proto.Marshal(&merchantpaymentsv1.PaymentEvidence{
		Frames:  []*merchantpaymentsv1.Frame{{Jpeg: []byte("best face frame")}},
		Gesture: merchantpaymentsv1.Gesture_GESTURE_VICTORY,
	})
	s.Require().NoError(err)

	tests := []struct {
		name     string
		evidence []byte
	}{
		{"one frame, when two are the least", oneFrame},
		{"not a PaymentEvidence", []byte{0xFF}},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given evidence that breaks the rules of its contract.

			// When the app sends it.
			_, submitErr := s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
				PaymentId: "MP-7Q4K-2291", Evidence: tt.evidence, KeyId: "key", Assertion: []byte{1},
			})

			// Then it is refused as a bad request.
			s.Require().Equal(codes.InvalidArgument, status.Code(submitErr), submitErr)
		})
	}
}
