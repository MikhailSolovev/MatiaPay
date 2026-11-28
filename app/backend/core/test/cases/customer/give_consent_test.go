package customer

import (
	"testing"
	"time"

	"github.com/stretchr/testify/suite"
	"go.mongodb.org/mongo-driver/v2/bson"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/test/base"
	accountv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/account/v1"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

type GiveConsentTestSuite struct {
	base.Suite
}

func TestGiveConsentSuite(t *testing.T) {
	suite.Run(t, new(GiveConsentTestSuite))
}

func (s *GiveConsentTestSuite) TestGiveConsent() {
	// Given a customer who has not started enrolment.
	before, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		IdDocument: enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
		Face:       enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
	}}, before)

	// When they agree to each of the three purposes, in the wording of November 2026.
	_, err = s.CustomerEnrolmentGRPCClient.GiveConsent(s.Ctx, &enrolmentv1.GiveConsentRequest{
		Purposes: []enrolmentv1.ConsentPurpose{
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID,
			enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO,
		},
		ConsentTextVersion: "2026-11",
	})

	// Then their account shows the consent.
	s.Require().NoError(err)

	after, err := s.CustomerAccountGRPCClient.GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(&accountv1.GetAccountResponse{Account: &accountv1.Account{
		ConsentGiven: true,
		IdDocument:   enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
		Face:         enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
	}}, after)

	// And we keep what they agreed to, in which wording, and when.
	customerID, err := bson.ObjectIDFromHex(base.CustomerID)
	s.Require().NoError(err)

	var stored domain.Customer

	err = s.DB.Collection("customers").FindOne(s.Ctx, bson.M{"_id": customerID}).Decode(&stored)
	s.Require().NoError(err)
	s.Require().WithinDuration(time.Now(), stored.Consent.GivenAt, time.Minute)
	stored.Consent.GivenAt = time.Time{}

	s.Require().Equal(domain.Customer{Consent: &domain.Consent{
		Purposes:    []domain.ConsentPurpose{domain.ConsentFaceData, domain.ConsentGovernmentID, domain.ConsentEnrolmentPhoto},
		TextVersion: "2026-11",
	}}, stored)

	// And the account of another customer shows nothing of it.
	other, err := accountv1.NewAccountServiceClient(s.Dial(base.OtherCustomerToken)).
		GetAccount(s.Ctx, &accountv1.GetAccountRequest{})
	s.Require().NoError(err)
	s.RequireProtoEQ(before, other)
}
