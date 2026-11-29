package customer

import (
	"io"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	cardv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/card/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
	customerpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/payments/v1"
	merchantpaymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

type EnrolAndPayTestSuite struct {
	base.Suite
}

func TestEnrolAndPaySuite(t *testing.T) {
	suite.Run(t, new(EnrolAndPayTestSuite))
}

// The whole way of a customer: enrol in the customer app, link a card, pay at a merchant's
// till with nothing but the face, and find the payment in the app.
func (s *EnrolAndPayTestSuite) TestEnrolAndPay() {
	// The face on Anna's ID photo, and Anna herself: cosine similarity 0.8.
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6
	annaFace := make([]float32, embeddingSize)
	annaFace[0] = 1

	live := float32(0.9)
	depth := float32(0.8)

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
		Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"errorCode":"0","orderStatus":3,"cardAuthInfo":{"maskedPan":"411111**1111"},"bindingInfo":{"bindingId":"binding-anna"}}`))}, nil).Once()

	// And who came back from the form to an account with face pay on.
	account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		DisplayName:    "Anna E.",
		ConsentGiven:   true,
		IdDocument:     enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
		Face:           enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
		Card:           &cardv1.Card{MaskedNumber: "411111**1111"},
		FacePayEnabled: true,
	}}, account)

	// The vector index follows the collection with a delay: wait until a search finds Anna.
	s.Require().Eventually(func() bool {
		found, searchErr := s.DB.Collection("face_templates").Aggregate(s.Ctx, bson.A{bson.M{"$vectorSearch": bson.M{
			"index": "face_vector", "path": "embedding", "queryVector": annaFace, "numCandidates": 10, "limit": 1,
		}}})

		return searchErr == nil && found.Next(s.Ctx)
	}, base.DefaultTestTimeout, 200*time.Millisecond, "the vector index never showed the template")

	// And a payment of €12.50 at a merchant's till.
	started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 1250, Currency: "EUR"}})
	s.Require().NoError(err)

	// And Anna at the till, showing the asked gesture.
	evidence := &merchantpaymentsv1.PaymentEvidence{
		Frames: []*merchantpaymentsv1.Frame{
			{Jpeg: []byte("best face frame"), Depth: &commonv1.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}}},
			{Jpeg: []byte("gesture frame")},
		},
		Gesture:      started.GetGesture(),
		GestureScore: 0.9,
	}

	// And a face service that finds her, live, in the frame.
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
				{Embedding: annaFace, LivenessScore: &live, DepthScore: &depth},
			}}},
			EmbeddingModel: embeddingModel,
			LivenessModel:  livenessModel,
		}, nil).Once()

	// And an acquirer that registers the order for Anna, charges the card it stored for her,
	// and says the order is paid.
	s.JCCExternalClient.EXPECT().
		Do(mock.MatchedBy(func(request *http.Request) bool {
			body, _ := request.GetBody()
			form, _ := io.ReadAll(body)

			return request.URL.String() == base.JCCURL+"/register.do" && string(form) == url.Values{
				"userName": {base.JCCUsername}, "password": {base.JCCPassword},
				"orderNumber": {started.GetPayment().GetId()}, "amount": {"1250"}, "currency": {"978"},
				"clientId": {base.CustomerID}, "returnUrl": {"https://matiapay.invalid/"}, "sessionTimeoutSecs": {"120"},
			}.Encode()
		})).
		Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"orderId":"jcc-order-2"}`))}, nil).Once()

	s.JCCExternalClient.EXPECT().
		Do(mock.MatchedBy(func(request *http.Request) bool {
			body, _ := request.GetBody()
			form, _ := io.ReadAll(body)

			return request.URL.String() == base.JCCURL+"/paymentOrderBinding.do" && string(form) == url.Values{
				"userName": {base.JCCUsername}, "password": {base.JCCPassword},
				"mdOrder": {"jcc-order-2"}, "bindingId": {"binding-anna"}, "tii": {"F"},
			}.Encode()
		})).
		Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"info":"Your order is proceeded","errorCode":0}`))}, nil).Once()

	s.JCCExternalClient.EXPECT().
		Do(mock.MatchedBy(func(request *http.Request) bool {
			body, _ := request.GetBody()
			form, _ := io.ReadAll(body)

			return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do" && string(form) == url.Values{
				"userName": {base.JCCUsername}, "password": {base.JCCPassword}, "orderNumber": {started.GetPayment().GetId()},
			}.Encode()
		})).
		Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"errorCode":"0","orderStatus":2,"actionCode":0}`))}, nil).Once()

	// When the merchant's app sends the evidence.
	paid, err := s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
		PaymentId: started.GetPayment().GetId(), Evidence: evidence,
	})

	// Then the merchant sees the payment paid, and by whom.
	wantPaid := proto.CloneOf(started.GetPayment())
	wantPaid.Status = commonv1.PaymentStatus_PAYMENT_STATUS_PAID
	wantPaid.CustomerDisplayName = "Anna E."

	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.SubmitPaymentEvidenceResponse{Payment: wantPaid}, paid)

	// And Anna finds it in her app, in the list and by itself.
	want := &customerpaymentsv1.Payment{
		Id:        started.GetPayment().GetId(),
		Amount:    &commonv1.Money{AmountMinor: 1250, Currency: "EUR"},
		Status:    commonv1.PaymentStatus_PAYMENT_STATUS_PAID,
		CreatedAt: started.GetPayment().GetCreatedAt(),
	}

	list, err := s.CustomerPaymentsGRPCClient.ListPayments(s.Ctx, &customerpaymentsv1.ListPaymentsRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&customerpaymentsv1.ListPaymentsResponse{Payments: []*customerpaymentsv1.Payment{want}}, list)

	one, err := s.CustomerPaymentsGRPCClient.GetPayment(s.Ctx, &customerpaymentsv1.GetPaymentRequest{PaymentId: want.GetId()})
	s.Require().NoError(err)
	s.RequireProtoEQ(&customerpaymentsv1.GetPaymentResponse{Payment: want}, one)
}
