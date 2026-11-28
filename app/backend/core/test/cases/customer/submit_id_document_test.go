package customer

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"testing"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

const (
	// The models the face service reports.
	embeddingModel = "test/arcface"
	livenessModel  = "test/minifas"
	embeddingSize  = 512

	// Anna's passport: the specimen of ICAO 9303, valid until 15 April 2035.
	annaPassport = "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\n" +
		"L898902C36UTO7408122F3504152ZE184226B<<<<<16"
	// Anna's identity card, the same way.
	annaIdentityCard = "I<UTOD231458907<<<<<<<<<<<<<<<\n" +
		"7408122F3504152UTO<<<<<<<<<<<2\n" +
		"ERIKSSON<<ANNA<MARIA<<<<<<<<<<"
)

type SubmitIDDocumentTestSuite struct {
	base.Suite
}

func TestSubmitIDDocumentSuite(t *testing.T) {
	suite.Run(t, new(SubmitIDDocumentTestSuite))
}

func (s *SubmitIDDocumentTestSuite) TestSubmitIDDocument() {
	// The face on the document's photo, and the same photo printed a second time, small and faint.
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6
	faintFace := make([]float32, embeddingSize)
	faintFace[0], faintFace[2] = 0.6, 0.8

	tests := []struct {
		name string
		mrz  string
		// faces is what the face service finds on the image; nil when it must not be asked.
		faces      []*facev1.Face
		wantStatus enrolmentv1.StepStatus
		// What is kept of an accepted document: the key that stands for its number, and the name.
		wantIDKeyOf     string
		wantDisplayName string
	}{
		{
			name:            "a passport",
			mrz:             annaPassport,
			faces:           []*facev1.Face{{Embedding: photoFace, Box: &facev1.BoundingBox{XMin: 100, YMin: 200, XMax: 400, YMax: 600}}},
			wantStatus:      enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
			wantIDKeyOf:     "UTO|P|L898902C3",
			wantDisplayName: "Anna E.",
		},
		{
			name: "an identity card that prints the photo twice: the large one is the photo",
			mrz:  annaIdentityCard,
			faces: []*facev1.Face{
				{Embedding: faintFace, Box: &facev1.BoundingBox{XMin: 700, YMin: 300, XMax: 780, YMax: 400}},
				{Embedding: photoFace, Box: &facev1.BoundingBox{XMin: 100, YMin: 200, XMax: 400, YMax: 600}},
			},
			wantStatus:      enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
			wantIDKeyOf:     "UTO|I|D23145890",
			wantDisplayName: "Anna E.",
		},
		{
			name:       "a page without a face on it",
			mrz:        annaPassport,
			faces:      []*facev1.Face{},
			wantStatus: enrolmentv1.StepStatus_STEP_STATUS_REJECTED,
		},
		{
			name: "a zone the camera misread: a digit of the number is wrong",
			mrz: "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\n" +
				"L898902C46UTO7408122F3504152ZE184226B<<<<<16",
			wantStatus: enrolmentv1.StepStatus_STEP_STATUS_REJECTED,
		},
		{
			name: "a passport that expired in 2012",
			mrz: "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\n" +
				"L898902C36UTO7408122F1204159ZE184226B<<<<<10",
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

			// And a face service that is asked about the image of the document, without liveness:
			// a printed photo is not live.
			if tt.faces != nil {
				s.FaceExternalClient.EXPECT().
					Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
						return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("photo page")}}}, request)
					})).
					Return(&facev1.AnalyzeResponse{
						Results:        []*facev1.ImageResult{{Faces: tt.faces}},
						EmbeddingModel: embeddingModel,
					}, nil).Once()
			}

			// When the app sends the zone it read and the image of the photo page.
			got, err := s.CustomerEnrolmentGRPCClient.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
				Mrz: tt.mrz, DocumentImage: []byte("photo page"),
			})

			// Then the document is accepted, or rejected for another try.
			s.Require().NoError(err)
			s.RequireProtoEQ(&enrolmentv1.SubmitIdDocumentResponse{Status: tt.wantStatus}, got)

			// And the account shows the step, with the holder's name once the document is accepted.
			account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
			s.Require().NoError(err)
			s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
				DisplayName:  tt.wantDisplayName,
				ConsentGiven: true,
				IdDocument:   tt.wantStatus,
				Face:         enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
			}}, account)

			// And of an accepted document we keep the face of its photo, for the selfie to match,
			// and a key that stands for its number: never the number, never the image.
			customerID, err := bson.ObjectIDFromHex(base.CustomerID)
			s.Require().NoError(err)

			var stored struct {
				IDKey   string               `bson:"idKey"`
				IDPhoto *domain.FaceTemplate `bson:"idPhoto"`
			}

			err = s.DB.Collection("customers").FindOne(s.Ctx, bson.M{"_id": customerID}).Decode(&stored)
			s.Require().NoError(err)

			want := stored
			want.IDKey, want.IDPhoto = "", nil

			if tt.wantIDKeyOf != "" {
				idKey := hmac.New(sha256.New, []byte(s.Cfg.Enrolment.IDKeySecret))
				idKey.Write([]byte(tt.wantIDKeyOf))

				want.IDKey = hex.EncodeToString(idKey.Sum(nil))
				want.IDPhoto = &domain.FaceTemplate{Embedding: photoFace, Model: embeddingModel}
			}

			s.Require().Equal(want, stored)

			// The next case starts with a customer we never heard from.
			_, err = s.DB.Collection("customers").DeleteMany(s.Ctx, bson.M{})
			s.Require().NoError(err)
		})
	}
}

// One document is one account: the same document on a second account goes to a person.
func (s *SubmitIDDocumentTestSuite) TestSubmitIDDocument_OfAnotherAccount() {
	photoFace := make([]float32, embeddingSize)
	photoFace[0], photoFace[1] = 0.8, 0.6

	// Given another customer whose ID document, Anna's passport, was accepted.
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
			return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("photo page")}}}, request)
		})).
		Return(&facev1.AnalyzeResponse{
			Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{{Embedding: photoFace}}}},
			EmbeddingModel: embeddingModel,
		}, nil).Once()

	accepted, err := otherEnrolment.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
		Mrz: annaPassport, DocumentImage: []byte("photo page"),
	})
	s.Require().NoError(err)
	s.RequireProtoEQ(&enrolmentv1.SubmitIdDocumentResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED}, accepted)

	// And a customer who gave their consent.
	_, err = s.CustomerEnrolmentGRPCClient.GiveConsent(s.Ctx, &enrolmentv1.GiveConsentRequest{
		Purposes: []enrolmentv1.ConsentPurpose{
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
		},
		ConsentTextVersion: "2026-11",
	})
	s.Require().NoError(err)

	// And a face service that finds the photo on another image of the same passport.
	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("photo page, second scan")}}}, request)
		})).
		Return(&facev1.AnalyzeResponse{
			Results:        []*facev1.ImageResult{{Faces: []*facev1.Face{{Embedding: photoFace}}}},
			EmbeddingModel: embeddingModel,
		}, nil).Once()

	// When this customer sends the same passport.
	got, err := s.CustomerEnrolmentGRPCClient.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
		Mrz: annaPassport, DocumentImage: []byte("photo page, second scan"),
	})

	// Then it is neither accepted nor rejected: a person has to look at it.
	s.Require().NoError(err)
	s.RequireProtoEQ(&enrolmentv1.SubmitIdDocumentResponse{Status: enrolmentv1.StepStatus_STEP_STATUS_IN_REVIEW}, got)

	// And the account says so, without the holder's name.
	account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		ConsentGiven: true,
		IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_IN_REVIEW,
		Face:         enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
	}}, account)

	// And the first account keeps its document.
	otherAccount, err := accountv1.NewAccountServiceClient(s.Dial(base.OtherCustomerToken)).
		GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		DisplayName:  "Anna E.",
		ConsentGiven: true,
		IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
		Face:         enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
	}}, otherAccount)
}

func (s *SubmitIDDocumentTestSuite) TestSubmitIDDocument_BeforeConsent() {
	// Given a customer who has not given their consent.

	// When the app sends an ID document.
	_, err := s.CustomerEnrolmentGRPCClient.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
		Mrz: annaPassport, DocumentImage: []byte("photo page"),
	})

	// Then it is refused as out of order, and nobody looks at the document.
	s.Require().Equal(codes.FailedPrecondition, status.Code(err), err)
}

func (s *SubmitIDDocumentTestSuite) TestSubmitIDDocument_ImageNotReadable() {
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

	// And a face service that cannot read the image.
	s.FaceExternalClient.EXPECT().
		Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
			return proto.Equal(&facev1.AnalyzeRequest{Images: []*facev1.Image{{Data: []byte("not an image")}}}, request)
		})).
		Return(nil, status.Error(codes.InvalidArgument, "images[0].data: not a JPEG or PNG")).Once()

	// When the app sends it as the image of the document.
	_, err = s.CustomerEnrolmentGRPCClient.SubmitIdDocument(s.Ctx, &enrolmentv1.SubmitIdDocumentRequest{
		Mrz: annaPassport, DocumentImage: []byte("not an image"),
	})

	// Then it is refused as a bad request.
	s.Require().Equal(codes.InvalidArgument, status.Code(err), err)

	// And the step stays where it was.
	account, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		ConsentGiven: true,
		IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
		Face:         enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
	}}, account)
}
