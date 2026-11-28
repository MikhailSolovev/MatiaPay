package customer

import (
	"testing"
	"time"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

type SubmitSelfieTestSuite struct {
	base.Suite
}

func TestSubmitSelfieSuite(t *testing.T) {
	suite.Run(t, new(SubmitSelfieTestSuite))
}

func (s *SubmitSelfieTestSuite) TestSubmitSelfie() {
	// The face on Anna's ID photo.
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6
	// Anna looking at the camera, cosine similarity 0.8 with the photo, and with her head
	// turned, 0.48.
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1
	annaTurned := make([]float32, embeddingSize)
	annaTurned[0], annaTurned[2] = 0.6, 0.8
	// Somebody else: cosine similarity 0 with the photo.
	strangerFace := make([]float32, embeddingSize)
	strangerFace[3] = 1

	live, notLive := float32(0.9), float32(0.2)

	tests := []struct {
		name string
		// What the face service finds in the frame of the turned head, and in the one that
		// looks at the camera.
		turned     []*facev1.Face
		straight   []*facev1.Face
		wantStatus enrolmentv1.StepStatus
	}{
		{
			name:       "the live person of the ID photo",
			turned:     []*facev1.Face{{Embedding: annaTurned, LivenessScore: &live}},
			straight:   []*facev1.Face{{Embedding: annaFace, LivenessScore: &live}},
			wantStatus: enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
		},
		{
			name:       "a frame without a face",
			turned:     []*facev1.Face{},
			straight:   []*facev1.Face{{Embedding: annaFace, LivenessScore: &live}},
			wantStatus: enrolmentv1.StepStatus_STEP_STATUS_REJECTED,
		},
		{
			name:   "two people in a frame",
			turned: []*facev1.Face{{Embedding: annaTurned, LivenessScore: &live}},
			straight: []*facev1.Face{
				{Embedding: annaFace, LivenessScore: &live}, {Embedding: strangerFace, LivenessScore: &live},
			},
			wantStatus: enrolmentv1.StepStatus_STEP_STATUS_REJECTED,
		},
		{
			name:       "a picture of Anna held to the camera",
			turned:     []*facev1.Face{{Embedding: annaTurned, LivenessScore: &live}},
			straight:   []*facev1.Face{{Embedding: annaFace, LivenessScore: &notLive}},
			wantStatus: enrolmentv1.StepStatus_STEP_STATUS_REJECTED,
		},
		{
			name:       "a live person who is not the one of the ID photo",
			turned:     []*facev1.Face{{Embedding: strangerFace, LivenessScore: &live}},
			straight:   []*facev1.Face{{Embedding: strangerFace, LivenessScore: &live}},
			wantStatus: enrolmentv1.StepStatus_STEP_STATUS_REJECTED,
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a customer who gave their consent.
			_, err := s.CustomerEnrolmentGRPCClient.GiveConsent(s.Ctx, &enrolmentv1.GiveConsentRequest{
				Purposes: []enrolmentv1.ConsentPurpose{
					enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
					enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
					enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
				},
				ConsentTextVersion: "2026-11",
			})
			s.Require().NoError(err)

			// And whose ID document, Anna's passport, was accepted.
			s.FaceExternalClient.EXPECT().
				Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
					return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("photo page")}}}, request)
				})).
				Return(&facev1.AnalyzeResponse{
					Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{{Embedding: photoFace}}}},
					EmbeddingModel: embeddingModel,
				}, nil).Once()

			document, err := s.CustomerEnrolmentGRPCClient.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
				Mrz: annaPassport, DocumentImage: []byte("photo page"),
			})
			s.Require().NoError(err)
			s.RequireProtoEQ(&enrolmentv1.SubmitIdDocumentResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED}, document)

			// And a face service that is asked about the two frames of the head turn together, with liveness.
			s.FaceExternalClient.EXPECT().
				Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
					return proto.Equal(&facev1.AnalyzeRequest{
						Images:        []*facev1.Image{{Data: []byte("head turned")}, {Data: []byte("looking at the camera")}},
						CheckLiveness: true,
					}, request)
				})).
				Return(&facev1.AnalyzeResponse{
					Results:        []*facev1.ImageResult{{Faces: tt.turned}, {Faces: tt.straight}},
					EmbeddingModel: embeddingModel,
					LivenessModel:  livenessModel,
				}, nil).Once()

			// When the app sends the frames.
			got, err := s.CustomerEnrolmentGRPCClient.SubmitSelfie(s.Ctx, &enrolmentv1.SubmitSelfieRequest{
				Frames: [][]byte{[]byte("head turned"), []byte("looking at the camera")},
			})

			// Then the face is accepted, or rejected for another try.
			s.Require().NoError(err)
			s.RequireProtoEQ(&enrolmentv1.SubmitSelfieResponse{Status: tt.wantStatus}, got)

			// And the account shows the step. Face pay still waits for a card.
			account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
			s.Require().NoError(err)
			s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
				DisplayName:  "Anna E.",
				ConsentGiven: true,
				IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
				Face:         tt.wantStatus,
			}}, account)

			// And an accepted face leaves one template, the till's way to know Anna: the frame
			// closest to the ID photo, the one that looks at the camera. A rejected face leaves none.
			customerID, err := bson.ObjectIDFromHex(base.CustomerID)
			s.Require().NoError(err)

			found, err := s.DB.Collection("face_templates").Find(s.Ctx, bson.M{})
			s.Require().NoError(err)

			var templates []bson.M
			s.Require().NoError(found.All(s.Ctx, &templates))

			var want []bson.M
			if tt.wantStatus == enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED {
				s.Require().Len(templates, 1)
				s.Require().WithinDuration(time.Now(), templates[0]["createdAt"].(bson.DateTime).Time(), time.Minute)

				embedding := make(bson.A, embeddingSize)
				for i, value := range annaFace {
					embedding[i] = float64(value)
				}

				want = []bson.M{{
					"_id": templates[0]["_id"], "userId": customerID, "embedding": embedding,
					"model": embeddingModel, "status": "active", "createdAt": templates[0]["createdAt"],
				}}
			}

			s.Require().Equal(want, templates)

			// The next case starts with a customer we never heard from.
			_, err = s.DB.Collection("customers").DeleteMany(s.Ctx, bson.M{})
			s.Require().NoError(err)
			_, err = s.DB.Collection("face_templates").DeleteMany(s.Ctx, bson.M{})
			s.Require().NoError(err)
		})
	}
}

// One face is one account: a face the till could take for another customer's goes to a person.
func (s *SubmitSelfieTestSuite) TestSubmitSelfie_LooksLikeAnotherCustomer() {
	// The face on the passport's photo, and on the identity card's.
	passportFace := make([]float32, embeddingSize)
	passportFace[0], passportFace[1] = 0.8, 0.6
	cardFace := make([]float32, embeddingSize)
	cardFace[0], cardFace[2] = 0.8, 0.6
	// Anna, at her first enrolment and at the second: cosine similarity 0.96 between the two.
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1
	annaAgain := make([]float32, embeddingSize)
	annaAgain[0], annaAgain[3] = 0.96, 0.28

	live := float32(0.9)

	// Given Anna, enrolled on another account with her passport.
	otherEnrolment := enrolmentv1.NewEnrolmentServiceClient(s.Dial(base.OtherCustomerToken))

	_, err := otherEnrolment.GiveConsent(s.Ctx, &enrolmentv1.GiveConsentRequest{
		Purposes: []enrolmentv1.ConsentPurpose{
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
		},
		ConsentTextVersion: "2026-11",
	})
	s.Require().NoError(err)

	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("passport photo page")}}}, request)
		})).
		Return(&facev1.AnalyzeResponse{
			Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{{Embedding: passportFace}}}},
			EmbeddingModel: embeddingModel,
		}, nil).Once()

	_, err = otherEnrolment.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
		Mrz: annaPassport, DocumentImage: []byte("passport photo page"),
	})
	s.Require().NoError(err)

	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{
				Images:        []*facev1.Image{{Data: []byte("first: head turned")}, {Data: []byte("first: looking at the camera")}},
				CheckLiveness: true,
			}, request)
		})).
		Return(&facev1.AnalyzeResponse{
			Results: []*facev1.ImageResult{
				{Faces: []*facev1.Face{{Embedding: annaFace, LivenessScore: &live}}},
				{Faces: []*facev1.Face{{Embedding: annaFace, LivenessScore: &live}}},
			},
			EmbeddingModel: embeddingModel,
			LivenessModel:  livenessModel,
		}, nil).Once()

	first, err := otherEnrolment.SubmitSelfie(s.Ctx, &enrolmentv1.SubmitSelfieRequest{
		Frames: [][]byte{[]byte("first: head turned"), []byte("first: looking at the camera")},
	})
	s.Require().NoError(err)
	s.RequireProtoEQ(&enrolmentv1.SubmitSelfieResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED}, first)

	// The vector index follows the collection with a delay: wait until a search finds her.
	s.Require().Eventually(func() bool {
		found, searchErr := s.DB.Collection("face_templates").Aggregate(s.Ctx, bson.A{bson.M{"$vectorSearch": bson.M{
			"index": "face_vector", "path": "embedding", "queryVector": annaFace, "numCandidates": 10, "limit": 1,
		}}})

		return searchErr == nil && found.Next(s.Ctx)
	}, base.DefaultTestTimeout, 200*time.Millisecond, "the vector index never showed the template")

	// And a second account, opened with her identity card: another document, so nothing
	// about the document gives her away.
	_, err = s.CustomerEnrolmentGRPCClient.GiveConsent(s.Ctx, &enrolmentv1.GiveConsentRequest{
		Purposes: []enrolmentv1.ConsentPurpose{
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
		},
		ConsentTextVersion: "2026-11",
	})
	s.Require().NoError(err)

	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("identity card")}}}, request)
		})).
		Return(&facev1.AnalyzeResponse{
			Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{{Embedding: cardFace}}}},
			EmbeddingModel: embeddingModel,
		}, nil).Once()

	document, err := s.CustomerEnrolmentGRPCClient.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
		Mrz: annaIdentityCard, DocumentImage: []byte("identity card"),
	})
	s.Require().NoError(err)
	s.RequireProtoEQ(&enrolmentv1.SubmitIdDocumentResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED}, document)

	// And a face service that sees Anna, live, in the selfie of the second account.
	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{
				Images:        []*facev1.Image{{Data: []byte("second: head turned")}, {Data: []byte("second: looking at the camera")}},
				CheckLiveness: true,
			}, request)
		})).
		Return(&facev1.AnalyzeResponse{
			Results: []*facev1.ImageResult{
				{Faces: []*facev1.Face{{Embedding: annaAgain, LivenessScore: &live}}},
				{Faces: []*facev1.Face{{Embedding: annaAgain, LivenessScore: &live}}},
			},
			EmbeddingModel: embeddingModel,
			LivenessModel:  livenessModel,
		}, nil).Once()

	// When the app of the second account sends the selfie.
	got, err := s.CustomerEnrolmentGRPCClient.SubmitSelfie(s.Ctx, &enrolmentv1.SubmitSelfieRequest{
		Frames: [][]byte{[]byte("second: head turned"), []byte("second: looking at the camera")},
	})

	// Then it is neither accepted nor rejected: a person has to look at it.
	s.Require().NoError(err)
	s.RequireProtoEQ(&enrolmentv1.SubmitSelfieResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_IN_REVIEW}, got)

	// And the account says so.
	account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		DisplayName:  "Anna E.",
		ConsentGiven: true,
		IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
		Face:         enrolmentv1.StepStatus_STEP_STATUS_IN_REVIEW,
	}}, account)

	// And the till still knows one Anna: the second face was not stored.
	templates, err := s.DB.Collection("face_templates").CountDocuments(s.Ctx, bson.M{})
	s.Require().NoError(err)
	s.Require().EqualValues(1, templates)

	// And while the person looks at it, the second account cannot try again.
	_, err = s.CustomerEnrolmentGRPCClient.SubmitSelfie(s.Ctx, &enrolmentv1.SubmitSelfieRequest{
		Frames: [][]byte{[]byte("second: head turned"), []byte("second: looking at the camera")},
	})
	s.Require().Equal(codes.FailedPrecondition, status.Code(err), err)
}

func (s *SubmitSelfieTestSuite) TestSubmitSelfie_BeforeIDDocument() {
	// Given a customer who gave their consent, and no ID document yet.
	_, err := s.CustomerEnrolmentGRPCClient.GiveConsent(s.Ctx, &enrolmentv1.GiveConsentRequest{
		Purposes: []enrolmentv1.ConsentPurpose{
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
		},
		ConsentTextVersion: "2026-11",
	})
	s.Require().NoError(err)

	// When the app sends a selfie.
	_, err = s.CustomerEnrolmentGRPCClient.SubmitSelfie(s.Ctx, &enrolmentv1.SubmitSelfieRequest{
		Frames: [][]byte{[]byte("head turned"), []byte("looking at the camera")},
	})

	// Then it is refused as out of order, and nobody looks at the frames.
	s.Require().Equal(codes.FailedPrecondition, status.Code(err), err)
}
