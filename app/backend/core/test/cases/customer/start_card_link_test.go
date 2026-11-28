package customer

import (
	"io"
	"net/http"
	"net/url"
	"strings"
	"testing"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

type StartCardLinkTestSuite struct {
	base.Suite
}

func TestStartCardLinkSuite(t *testing.T) {
	suite.Run(t, new(StartCardLinkTestSuite))
}

// The card is the last step of enrolment. Anna types it into the acquirer's own form, so its
// number never passes through us: we only ask the acquirer for the order that form opens with.
func (s *StartCardLinkTestSuite) TestStartCardLink() {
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

	// And an acquirer that is asked, in JCC's own format, for an order that charges nothing and
	// stores the card for Anna.
	var linkOrder string

	s.JCCExternalClient.EXPECT().
		Do(mock.MatchedBy(func(request *http.Request) bool {
			body, _ := request.GetBody()
			raw, _ := io.ReadAll(body)
			form, _ := url.ParseQuery(string(raw))

			// The order's number is our own, new for every try.
			linkOrder = form.Get("orderNumber")
			form.Del("orderNumber")

			return request.URL.String() == base.JCCURL+"/register.do" && strings.HasPrefix(linkOrder, "CL-") &&
				form.Encode() == url.Values{
					"userName": {base.JCCUsername}, "password": {base.JCCPassword},
					"amount": {"0"}, "currency": {"978"}, "clientId": {base.CustomerID},
					"returnUrl": {"https://matiapay.invalid/"}, "features": {"VERIFY", "FORCE_CREATE_BINDING"},
				}.Encode()
		})).
		Return(&http.Response{
			StatusCode: http.StatusOK,
			Body:       io.NopCloser(strings.NewReader(`{"orderId":"jcc-order-1","formUrl":"https://jcc.test/payment/form?mdOrder=jcc-order-1"}`)),
		}, nil).Once()

	// When the app starts linking a card.
	got, err := s.CustomerCardGRPCClient.StartCardLink(s.Ctx, &cardv1.StartCardLinkRequest{})

	// Then it gets the acquirer's order to open the card form with.
	s.Require().NoError(err)
	s.RequireProtoEQ(&cardv1.StartCardLinkResponse{JccOrderId: "jcc-order-1"}, got)

	// And we remember our number of the order, to ask the acquirer what became of it.
	customerID, err := bson.ObjectIDFromHex(base.CustomerID)
	s.Require().NoError(err)

	var stored bson.M

	err = s.DB.Collection("cards").FindOne(s.Ctx, bson.M{}).Decode(&stored)
	s.Require().NoError(err)
	s.Require().Equal(bson.M{"_id": stored["_id"], "userId": customerID, "status": "pending", "linkOrder": linkOrder}, stored)
}

func (s *StartCardLinkTestSuite) TestStartCardLink_BeforeTheFaceIsAccepted() {
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6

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

	// And who has not sent a selfie yet.

	// When the app starts linking a card.
	_, err = s.CustomerCardGRPCClient.StartCardLink(s.Ctx, &cardv1.StartCardLinkRequest{})

	// Then it is refused as out of order, and the acquirer is not asked for anything.
	s.Require().Equal(codes.FailedPrecondition, status.Code(err), err)
}
