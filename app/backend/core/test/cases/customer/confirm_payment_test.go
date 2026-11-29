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
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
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

type ConfirmPaymentTestSuite struct {
	base.Suite
}

func TestConfirmPaymentSuite(t *testing.T) {
	suite.Run(t, new(ConfirmPaymentTestSuite))
}

// A payment over the face-only limit is not charged on the face alone: it waits until the
// payer confirms it on their own phone (product decision 0007). This is the whole way.
func (s *ConfirmPaymentTestSuite) TestConfirmPayment() {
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

	// And a payment of €60, over the face-only limit of €50, at a merchant's till.
	started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
		&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 6000, Currency: "EUR"}})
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

	// When the merchant's app sends the evidence.
	waiting, err := s.MerchantPaymentsGRPCClient.SubmitPaymentEvidence(s.Ctx, &merchantpaymentsv1.SubmitPaymentEvidenceRequest{
		PaymentId: started.GetPayment().GetId(), Evidence: evidence,
	})

	// Then the merchant sees the payment wait for the payer, without a name: the face alone was
	// not sure enough. And the acquirer was not asked for anything.
	wantWaiting := proto.CloneOf(started.GetPayment())
	wantWaiting.Status = commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION

	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.SubmitPaymentEvidenceResponse{Payment: wantWaiting}, waiting)

	// And Anna finds it in her app, asking for her confirmation.
	want := &customerpaymentsv1.Payment{
		Id:                 started.GetPayment().GetId(),
		Amount:             &commonv1.Money{AmountMinor: 6000, Currency: "EUR"},
		Status:             commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION,
		CreatedAt:          started.GetPayment().GetCreatedAt(),
		ConfirmationReason: customerpaymentsv1.ConfirmationReason_CONFIRMATION_REASON_FACE_STEP_UP,
	}

	list, err := s.CustomerPaymentsGRPCClient.ListPayments(s.Ctx, &customerpaymentsv1.ListPaymentsRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&customerpaymentsv1.ListPaymentsResponse{Payments: []*customerpaymentsv1.Payment{want}}, list)

	// And an acquirer that, only now, registers the order for Anna, charges the card it stored
	// for her, and says the order is paid.
	s.JCCExternalClient.EXPECT().
		Do(mock.MatchedBy(func(request *http.Request) bool {
			body, _ := request.GetBody()
			form, _ := io.ReadAll(body)

			return request.URL.String() == base.JCCURL+"/register.do" && string(form) == url.Values{
				"userName": {base.JCCUsername}, "password": {base.JCCPassword},
				"orderNumber": {started.GetPayment().GetId()}, "amount": {"6000"}, "currency": {"978"},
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

	// When Anna approves the payment.
	confirmed, err := s.CustomerPaymentsGRPCClient.ConfirmPayment(s.Ctx,
		&customerpaymentsv1.ConfirmPaymentRequest{PaymentId: want.GetId(), Approve: true})

	// Then she sees it paid.
	want.Status = commonv1.PaymentStatus_PAYMENT_STATUS_PAID
	want.ConfirmationReason = customerpaymentsv1.ConfirmationReason_CONFIRMATION_REASON_UNSPECIFIED

	s.Require().NoError(err)
	s.RequireProtoEQ(&customerpaymentsv1.ConfirmPaymentResponse{Payment: want}, confirmed)

	// And so does the merchant's app, which polls the payment, now with her name.
	wantPaid := proto.CloneOf(started.GetPayment())
	wantPaid.Status = commonv1.PaymentStatus_PAYMENT_STATUS_PAID
	wantPaid.CustomerDisplayName = "Anna E."

	polled, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx, &merchantpaymentsv1.GetPaymentRequest{PaymentId: want.GetId()})
	s.Require().NoError(err)
	s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: wantPaid}, polled)
}

// Every answer that does not end in a charge declines the payment, and the merchant learns why.
func (s *ConfirmPaymentTestSuite) TestConfirmPayment_Declined() {
	tests := []struct {
		name    string
		approve bool
		// timeLeft is how long Anna still has to answer; negative when the time ran out.
		timeLeft time.Duration
		// cardRemoved: Anna removed her card while the payment waited.
		cardRemoved bool
		// The acquirer's answer to each call; "" when the call must not be made.
		registerAnswer string
		chargeAnswer   string
		statusAnswer   string
		wantReason     merchantpaymentsv1.DeclineReason
	}{
		{
			name:       "Anna rejects the payment",
			timeLeft:   time.Minute,
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_REJECTED_BY_PAYER,
		},
		{
			name:       "Anna approves after the time to answer ran out",
			approve:    true,
			timeLeft:   -time.Second,
			wantReason: merchantpaymentsv1.DeclineReason_DECLINE_REASON_EXPIRED,
		},
		{
			name:        "Anna approves, and has removed her card meanwhile",
			approve:     true,
			timeLeft:    time.Minute,
			cardRemoved: true,
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
		},
		{
			name:           "Anna approves, and the bank declines her card",
			approve:        true,
			timeLeft:       time.Minute,
			registerAnswer: `{"orderId":"jcc-order-2"}`,
			chargeAnswer:   `{"info":"Operation declined","errorCode":0}`,
			statusAnswer:   `{"errorCode":"0","orderStatus":6,"actionCode":116,"actionCodeDescription":"Not enough money"}`,
			wantReason:     merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
		},
	}

	customerID, err := bson.ObjectIDFromHex(base.CustomerID)
	s.Require().NoError(err)

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment of €60 that waits for Anna's confirmation, and her linked card. Both
			// set straight in the database, to keep this test about her answer: the whole way
			// there is in TestConfirmPayment.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 6000, Currency: "EUR"}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(), bson.M{"$set": bson.M{
				"status": "awaiting_confirmation", "customerId": base.CustomerID, "confirmBy": time.Now().Add(tt.timeLeft),
			}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("cards").DeleteMany(s.Ctx, bson.M{})
			s.Require().NoError(err)

			if !tt.cardRemoved {
				_, err = s.DB.Collection("cards").InsertOne(s.Ctx, bson.M{"userId": customerID, "bindingId": "binding-anna", "status": "active"})
				s.Require().NoError(err)
			}

			// And an acquirer that gets exactly these calls: register the order, charge Anna's
			// stored card, read the order's status.
			for method, answer := range map[string]string{
				"/register.do": tt.registerAnswer, "/paymentOrderBinding.do": tt.chargeAnswer, "/getOrderStatusExtended.do": tt.statusAnswer,
			} {
				if answer == "" {
					continue
				}

				s.JCCExternalClient.EXPECT().
					Do(mock.MatchedBy(func(request *http.Request) bool {
						return request.URL.String() == base.JCCURL+method
					})).
					Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(answer))}, nil).Once()
			}

			// When Anna answers in her app.
			got, err := s.CustomerPaymentsGRPCClient.ConfirmPayment(s.Ctx,
				&customerpaymentsv1.ConfirmPaymentRequest{PaymentId: started.GetPayment().GetId(), Approve: tt.approve})

			// Then she sees the payment declined.
			want := &customerpaymentsv1.ConfirmPaymentResponse{Payment: &customerpaymentsv1.Payment{
				Id:        started.GetPayment().GetId(),
				Amount:    &commonv1.Money{AmountMinor: 6000, Currency: "EUR"},
				Status:    commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
				CreatedAt: started.GetPayment().GetCreatedAt(),
			}}

			s.Require().NoError(err)
			s.RequireProtoEQ(want, got)

			// And the merchant's app, which polls the payment, learns why.
			wantDeclined := proto.CloneOf(started.GetPayment())
			wantDeclined.Status = commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED
			wantDeclined.DeclineReason = tt.wantReason

			polled, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})
			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: wantDeclined}, polled)

			// And the first answer stays: the opposite one changes nothing and charges nothing.
			again, err := s.CustomerPaymentsGRPCClient.ConfirmPayment(s.Ctx,
				&customerpaymentsv1.ConfirmPaymentRequest{PaymentId: started.GetPayment().GetId(), Approve: !tt.approve})
			s.Require().NoError(err)
			s.RequireProtoEQ(want, again)
		})
	}
}

// A charge the payer's bank asks 3-D Secure for is not declined: the payment waits until the
// payer passes it in their own app, in the acquirer's SDK (product decision 0011).
func (s *ConfirmPaymentTestSuite) TestConfirmPayment_ThreeDSecure() {
	tests := []struct {
		name string
		// finalAnswer is what the acquirer says about the order once the bank's check is over.
		finalAnswer string
		wantStatus  commonv1.PaymentStatus
		wantReason  merchantpaymentsv1.DeclineReason
	}{
		{
			name:        "Anna passes it, and her card is charged",
			finalAnswer: `{"errorCode":"0","orderStatus":2,"actionCode":0}`,
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_PAID,
		},
		{
			name:        "Anna does not pass it, and the acquirer closes the order",
			finalAnswer: `{"errorCode":"0","orderStatus":6,"actionCode":-2007,"actionCodeDescription":"Payment time limit has expired"}`,
			wantStatus:  commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
			wantReason:  merchantpaymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
		},
	}

	customerID, err := bson.ObjectIDFromHex(base.CustomerID)
	s.Require().NoError(err)

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment of €60 that waits for Anna's confirmation, and her linked card. Both
			// set straight in the database, as in TestConfirmPayment_Declined.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 6000, Currency: "EUR"}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(), bson.M{"$set": bson.M{
				"status": "awaiting_confirmation", "customerId": base.CustomerID, "confirmBy": time.Now().Add(time.Minute),
			}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("cards").DeleteMany(s.Ctx, bson.M{})
			s.Require().NoError(err)

			_, err = s.DB.Collection("cards").InsertOne(s.Ctx, bson.M{"userId": customerID, "bindingId": "binding-anna", "status": "active"})
			s.Require().NoError(err)

			// And an acquirer that registers the order and, asked to charge Anna's stored card,
			// answers that her bank wants 3-D Secure.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					return request.URL.String() == base.JCCURL+"/register.do"
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"orderId":"jcc-order-2"}`))}, nil).Once()

			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					return request.URL.String() == base.JCCURL+"/paymentOrderBinding.do"
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(
					`{"errorCode":0,"acsUrl":"https://acs.test/start","paReq":"eJxV","termUrl":"https://jcc.test/finish3ds"}`,
				))}, nil).Once()

			// When Anna approves the payment in her app.
			confirmed, err := s.CustomerPaymentsGRPCClient.ConfirmPayment(s.Ctx,
				&customerpaymentsv1.ConfirmPaymentRequest{PaymentId: started.GetPayment().GetId(), Approve: true})

			// Then the payment still waits for her, now for her bank's check, and her app gets
			// the acquirer's order to open the SDK with.
			want := &customerpaymentsv1.Payment{
				Id:                 started.GetPayment().GetId(),
				Amount:             &commonv1.Money{AmountMinor: 6000, Currency: "EUR"},
				Status:             commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION,
				CreatedAt:          started.GetPayment().GetCreatedAt(),
				ConfirmationReason: customerpaymentsv1.ConfirmationReason_CONFIRMATION_REASON_THREE_DS,
				JccOrderId:         "jcc-order-2",
			}

			s.Require().NoError(err)
			s.RequireProtoEQ(&customerpaymentsv1.ConfirmPaymentResponse{Payment: want}, confirmed)

			// And the merchant's app, which polls the payment, sees it waiting: the acquirer says
			// the bank's check is still open.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do"
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(
					`{"errorCode":"0","orderStatus":5,"attributes":[{"name":"mdOrder","value":"jcc-order-2"}]}`,
				))}, nil).Once()

			wantWaiting := proto.CloneOf(started.GetPayment())
			wantWaiting.Status = commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION

			polled, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})
			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: wantWaiting}, polled)

			// And rejecting it in our app changes nothing: this check is the bank's to end.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do"
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(
					`{"errorCode":"0","orderStatus":5,"attributes":[{"name":"mdOrder","value":"jcc-order-2"}]}`,
				))}, nil).Once()

			rejected, err := s.CustomerPaymentsGRPCClient.ConfirmPayment(s.Ctx,
				&customerpaymentsv1.ConfirmPaymentRequest{PaymentId: started.GetPayment().GetId(), Approve: false})
			s.Require().NoError(err)
			s.RequireProtoEQ(&customerpaymentsv1.ConfirmPaymentResponse{Payment: want}, rejected)

			// When the bank's check is over, and Anna's app asks what became of the payment.
			s.JCCExternalClient.EXPECT().
				Do(mock.MatchedBy(func(request *http.Request) bool {
					return request.URL.String() == base.JCCURL+"/getOrderStatusExtended.do"
				})).
				Return(&http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(tt.finalAnswer))}, nil).Once()

			got, err := s.CustomerPaymentsGRPCClient.GetPayment(s.Ctx,
				&customerpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})

			// Then she sees how it ended.
			s.Require().NoError(err)
			s.RequireProtoEQ(&customerpaymentsv1.GetPaymentResponse{Payment: &customerpaymentsv1.Payment{
				Id:        started.GetPayment().GetId(),
				Amount:    &commonv1.Money{AmountMinor: 6000, Currency: "EUR"},
				Status:    tt.wantStatus,
				CreatedAt: started.GetPayment().GetCreatedAt(),
			}}, got)

			// And so does the merchant's app, without the acquirer being asked again.
			wantEnded := proto.CloneOf(started.GetPayment())
			wantEnded.Status = tt.wantStatus
			wantEnded.DeclineReason = tt.wantReason

			polled, err = s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})
			s.Require().NoError(err)
			s.RequireProtoEQ(&merchantpaymentsv1.GetPaymentResponse{Payment: wantEnded}, polled)
		})
	}
}

func (s *ConfirmPaymentTestSuite) TestConfirmPayment_NotFound() {
	tests := []struct {
		name string
		// waitsFor is the customer the payment waits for.
		waitsFor string
		// paymentID is what the customer answers, instead of the payment.
		paymentID string
	}{
		{name: "a payment that waits for another customer", waitsFor: base.OtherCustomerID},
		{name: "a payment that does not exist", waitsFor: base.CustomerID, paymentID: "MP-7Q4K-2291"},
	}

	for _, tt := range tests {
		s.Run(tt.name, func() {
			// Given a payment that waits for a customer's confirmation; set straight in the
			// database, as in TestConfirmPayment_Declined.
			started, err := s.MerchantPaymentsGRPCClient.StartPayment(s.Ctx,
				&merchantpaymentsv1.StartPaymentRequest{Amount: &commonv1.Money{AmountMinor: 6000, Currency: "EUR"}})
			s.Require().NoError(err)

			_, err = s.DB.Collection("payments").UpdateByID(s.Ctx, started.GetPayment().GetId(), bson.M{"$set": bson.M{
				"status": "awaiting_confirmation", "customerId": tt.waitsFor, "confirmBy": time.Now().Add(time.Minute),
			}})
			s.Require().NoError(err)

			paymentID := started.GetPayment().GetId()
			if tt.paymentID != "" {
				paymentID = tt.paymentID
			}

			// When the customer's app approves a payment that is not theirs to answer.
			_, err = s.CustomerPaymentsGRPCClient.ConfirmPayment(s.Ctx,
				&customerpaymentsv1.ConfirmPaymentRequest{PaymentId: paymentID, Approve: true})

			// Then for them it does not exist.
			s.Require().Equal(codes.NotFound, status.Code(err), err)

			// And the payment still waits for its payer.
			polled, err := s.MerchantPaymentsGRPCClient.GetPayment(s.Ctx,
				&merchantpaymentsv1.GetPaymentRequest{PaymentId: started.GetPayment().GetId()})
			s.Require().NoError(err)
			s.Require().Equal(commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION, polled.GetPayment().GetStatus())
		})
	}
}
