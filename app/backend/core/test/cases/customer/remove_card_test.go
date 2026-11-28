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
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

type RemoveCardTestSuite struct {
	base.Suite
}

func TestRemoveCardSuite(t *testing.T) {
	suite.Run(t, new(RemoveCardTestSuite))
}

func (s *RemoveCardTestSuite) TestRemoveCard() {
	// The face on Anna's ID photo, and Anna herself: cosine similarity 0.8.
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1

	live := float32(0.9)

	// The acquirer's answer about the order of a card form Anna finished.
	stored := `{"errorCode":"0","orderStatus":3,"cardAuthInfo":{"maskedPan":"411111**1111"},"bindingInfo":{"bindingId":"binding-anna"}}`

	tests := []struct {
		name string
		// statusAnswer is what the acquirer says about the order of the card form.
		statusAnswer string
		// accountSeen: the app came back from the form and saw the card on the account.
		accountSeen bool
		// unlinkAnswer is the acquirer's answer to forgetting the card; "" when it must not be asked to.
		unlinkAnswer string
	}{
		{
			name:         "a linked card",
			statusAnswer: stored,
			accountSeen:  true,
			unlinkAnswer: `{"errorCode":"0","errorMessage":"Success"}`,
		},
		{
			name:         "a card the acquirer has forgotten already",
			statusAnswer: stored,
			accountSeen:  true,
			unlinkAnswer: `{"errorCode":"2","errorMessage":"Binging isn't active"}`,
		},
		{
			name:         "a card the acquirer stored, though the app never came back to see it",
			statusAnswer: stored,
			unlinkAnswer: `{"errorCode":"0","errorMessage":"Success"}`,
		},
		{
			name:         "a card form Anna never finished",
			statusAnswer: `{"errorCode":"0","orderStatus":0}`,
		},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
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

			// And who was sent to the acquirer's card form, with an order that charges nothing and
			// stores the card she types.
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
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"orderId":"jcc-order-1"}`))}, nil).Once()

			_, err = s.CustomerCardGRPCClient.StartCardLink(s.Ctx, &cardv1.StartCardLinkRequest{})
			s.Require().NoError(err)

			// And an acquirer that is asked once what became of that order.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					body, _ := request.GetBody()
					form, _ := io.ReadAll(body)

					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do" && string(form) == url.Values{
						"userName": {base.JCCUsername}, "password": {base.JCCPassword}, "orderNumber": {linkOrder},
					}.Encode()
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.statusAnswer))}, nil).Once()

			if tt.accountSeen {
				account, accountErr := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
				s.Require().NoError(accountErr)
				s.RequireProtoEQ(&cardv1.Card{MaskedNumber: "411111**1111"}, account.GetAccount().GetCard())
			}

			// And an acquirer that is asked to forget the card it stored, by its token.
			if tt.unlinkAnswer != "" {
				s.JCCExternalClient.EXPECT().
					Do(mock.MatchedBy(func(request *http.Request) bool {
						body, _ := request.GetBody()
						form, _ := io.ReadAll(body)

						return request.URL.String() == base.JCCURL+"/unBindCard.do" && string(form) == url.Values{
							"userName": {base.JCCUsername}, "password": {base.JCCPassword}, "bindingId": {"binding-anna"},
						}.Encode()
					})).
					Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.unlinkAnswer))}, nil).Once()
			}

			// When the app removes the card.
			_, err = s.CustomerCardGRPCClient.RemoveCard(s.Ctx, &cardv1.RemoveCardRequest{})

			// Then it is gone.
			s.Require().NoError(err)

			// And the account shows no card, and face pay is off until a new one is linked.
			account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
			s.Require().NoError(err)
			s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
				DisplayName:  "Anna E.",
				ConsentGiven: true,
				IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
				Face:         enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
			}}, account)

			// And nothing of the card is left with us.
			cards, err := s.DB.Collection("cards").CountDocuments(s.Ctx, bson.M{})
			s.Require().NoError(err)
			s.Require().Zero(cards)

			// The next case starts with a customer we never heard from.
			for _, collection := range []string{"customers", "face_templates"} {
				_, err = s.DB.Collection(collection).DeleteMany(s.Ctx, bson.M{})
				s.Require().NoError(err)
			}
		})
	}
}

func (s *RemoveCardTestSuite) TestRemoveCard_NoCard() {
	// Given a customer who never linked a card.

	// When the app removes the card.
	_, err := s.CustomerCardGRPCClient.RemoveCard(s.Ctx, &cardv1.RemoveCardRequest{})

	// Then there is nothing to do, and the acquirer is not asked.
	s.Require().NoError(err)
}
