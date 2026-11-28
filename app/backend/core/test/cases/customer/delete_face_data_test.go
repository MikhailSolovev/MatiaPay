package customer

import (
	"testing"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

type DeleteFaceDataTestSuite struct {
	base.Suite
}

func TestDeleteFaceDataSuite(t *testing.T) {
	suite.Run(t, new(DeleteFaceDataTestSuite))
}

func (s *DeleteFaceDataTestSuite) TestDeleteFaceData() {
	// The face on Anna's ID photo, and Anna herself: cosine similarity 0.8.
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1

	live := float32(0.9)

	// Given Anna, who gave her consent.
	_, err := s.CustomerEnrolmentGRPCClient.GiveConsent(s.Ctx, &enrolmentv1.GiveConsentRequest{
		Purposes: []enrolmentv1.ConsentPurpose{
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
		},
		ConsentTextVersion: "2026-11",
	})
	s.Require().NoError(err)

	// And whose passport was accepted.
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

	// And whose selfie was accepted: she is the live person of the passport's photo.
	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{
				Images:        []*facev1.Image{{Data: []byte("head turned")}, {Data: []byte("looking at the camera")}},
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

	face, err := s.CustomerEnrolmentGRPCClient.SubmitSelfie(s.Ctx, &enrolmentv1.SubmitSelfieRequest{
		Frames: [][]byte{[]byte("head turned"), []byte("looking at the camera")},
	})
	s.Require().NoError(err)
	s.RequireProtoEQ(&enrolmentv1.SubmitSelfieResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED}, face)

	// When she deletes her face data.
	_, err = s.CustomerAccountGRPCClient.DeleteFaceData(s.Ctx, &accountv1.DeleteFaceDataRequest{})

	// Then it is done.
	s.Require().NoError(err)

	// And her account is back before the ID document: without its photo no selfie can be checked.
	account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		DisplayName:  "Anna E.",
		ConsentGiven: true,
		IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
		Face:         enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
	}}, account)

	// And no face of hers is left with us: not the template the till knew her by, not the face
	// of her ID photo. Her consent, her name and the key of her passport stay.
	templates, err := s.DB.Collection("face_templates").CountDocuments(s.Ctx, bson.M{})
	s.Require().NoError(err)
	s.Require().Zero(templates)

	customerID, err := bson.ObjectIDFromHex(base.CustomerID)
	s.Require().NoError(err)

	var stored bson.M

	err = s.DB.Collection("customers").FindOne(s.Ctx, bson.M{"_id": customerID}).Decode(&stored)
	s.Require().NoError(err)
	s.Require().NotEmpty(stored["consent"])
	s.Require().NotEmpty(stored["idKey"])
	s.Require().Equal(bson.M{
		"_id": customerID, "consent": stored["consent"], "displayName": "Anna E.", "idKey": stored["idKey"],
	}, stored)

	// And she can enrol again with the same passport: it is still hers.
	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("photo page")}}}, request)
		})).
		Return(&facev1.AnalyzeResponse{
			Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{{Embedding: photoFace}}}},
			EmbeddingModel: embeddingModel,
		}, nil).Once()

	again, err := s.CustomerEnrolmentGRPCClient.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
		Mrz: annaPassport, DocumentImage: []byte("photo page"),
	})
	s.Require().NoError(err)
	s.RequireProtoEQ(&enrolmentv1.SubmitIdDocumentResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED}, again)
}
