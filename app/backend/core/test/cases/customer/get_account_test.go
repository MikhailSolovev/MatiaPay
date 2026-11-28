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
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

type GetAccountTestSuite struct {
	base.Suite
}

func TestGetAccountSuite(t *testing.T) {
	suite.Run(t, new(GetAccountTestSuite))
}

// After the app sent Anna to the acquirer's card form, it polls her account until the card
// shows up. Each poll asks the acquirer what became of the order.
func (s *GetAccountTestSuite) TestGetAccount_CardBeingLinked() {
	// The face on Anna's ID photo, and Anna herself: cosine similarity 0.8.
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1

	live := float32(0.9)

	tests := []struct {
		name string
		// statusAnswer is what the acquirer says about the order of the card form.
		statusAnswer string
		wantCard     *cardv1.Card
	}{
		{
			name: "Anna finished the form: the acquirer stored her card",
			statusAnswer: `{"errorCode":"0","errorMessage":"Success","orderStatus":3,"actionCode":0,` +
				`"cardAuthInfo":{"maskedPan":"411111**1111","expiration":"203412","cardholderName":"ANNA ERIKSSON"},` +
				`"bindingInfo":{"clientId":"` + base.CustomerID + `","bindingId":"binding-anna"}}`,
			wantCard: &cardv1.Card{MaskedNumber: "411111**1111"},
		},
		{
			name:         "Anna is still at the form",
			statusAnswer: `{"errorCode":"0","errorMessage":"Success","orderStatus":0,"actionCode":0}`,
		},
		{
			name:         "the bank refused the card",
			statusAnswer: `{"errorCode":"0","orderStatus":6,"actionCode":116,"cardAuthInfo":{"maskedPan":"411111**1111"}}`,
		},
		{
			name:         "the acquirer does not know the order any more",
			statusAnswer: `{"errorCode":"6","errorMessage":"Order not found"}`,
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

			// And who was sent to the acquirer's card form.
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

			_, err = s.CustomerCardGRPCClient.StartCardLink(s.Ctx, &cardv1.StartCardLinkRequest{})
			s.Require().NoError(err)

			// And an acquirer that is asked about that order, under our number of it.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					body, _ := request.GetBody()
					form, _ := io.ReadAll(body)

					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do" && string(form) == url.Values{
						"userName": {base.JCCUsername}, "password": {base.JCCPassword}, "orderNumber": {linkOrder},
					}.Encode()
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.statusAnswer))}, nil).Once()

			// When the app asks for the account.
			got, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})

			// Then the account shows the card and face pay is on, or it still waits for a card.
			want := &accountv1.GetAccountResponse{Account: &accountv1.Account{
				DisplayName:    "Anna E.",
				ConsentGiven:   true,
				IdDocument:     enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
				Face:           enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
				Card:           tt.wantCard,
				FacePayEnabled: tt.wantCard != nil,
			}}

			s.Require().NoError(err)
			s.RequireProtoEQ(want, got)

			if tt.wantCard != nil {
				// And we hold the acquirer's token of the card, which payments are charged
				// with, and the masked number: never the number.
				customerID, idErr := bson.ObjectIDFromHex(base.CustomerID)
				s.Require().NoError(idErr)

				var stored bson.M

				err = s.DB.Collection("cards").FindOne(s.Ctx, bson.M{}).Decode(&stored)
				s.Require().NoError(err)
				s.Require().Equal(bson.M{
					"_id": stored["_id"], "userId": customerID, "status": "active", "linkOrder": linkOrder,
					"bindingId": "binding-anna", "maskedNumber": "411111**1111",
				}, stored)

				// And the acquirer is not asked again: the card is ours to show from now on.
				again, againErr := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
				s.Require().NoError(againErr)
				s.RequireProtoEQ(want, again)

				// And a second card is refused: Anna removes this one first.
				_, err = s.CustomerCardGRPCClient.StartCardLink(s.Ctx, &cardv1.StartCardLinkRequest{})
				s.Require().Equal(codes.FailedPrecondition, status.Code(err), err)
			}

			// The next case starts with a customer we never heard from.
			for _, collection := range []string{"customers", "face_templates", "cards"} {
				_, err = s.DB.Collection(collection).DeleteMany(s.Ctx, bson.M{})
				s.Require().NoError(err)
			}
		})
	}
}
