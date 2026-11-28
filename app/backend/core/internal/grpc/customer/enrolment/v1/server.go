// Package v1 serves matiapay.client.customer.enrolment.v1.EnrolmentService.
package v1

import (
	"context"

	"google.golang.org/grpc"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/customer/auth"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/services/customer/enrolment"
	enrolmentv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/customer/enrolment/v1"
)

// StepStatusToProto is also what matiapay.client.customer.account.v1 shows the steps with.
var StepStatusToProto = map[domain.StepStatus]enrolmentv1.StepStatus{
	domain.StepNotStarted: enrolmentv1.StepStatus_STEP_STATUS_NOT_STARTED,
	domain.StepAccepted:   enrolmentv1.StepStatus_STEP_STATUS_ACCEPTED,
	domain.StepInReview:   enrolmentv1.StepStatus_STEP_STATUS_IN_REVIEW,
	domain.StepRejected:   enrolmentv1.StepStatus_STEP_STATUS_REJECTED,
}

var consentPurposeFromProto = map[enrolmentv1.ConsentPurpose]domain.ConsentPurpose{
	enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_FACE_DATA:       domain.ConsentFaceData,
	enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_GOVERNMENT_ID:   domain.ConsentGovernmentID,
	enrolmentv1.ConsentPurpose_CONSENT_PURPOSE_ENROLMENT_PHOTO: domain.ConsentEnrolmentPhoto,
}

// Server answers UNIMPLEMENTED for every RPC that has no method here yet.
type Server struct {
	enrolmentv1.UnimplementedEnrolmentServiceServer

	enrolment *enrolment.Service
}

func New(enrolmentService *enrolment.Service) *Server {
	return &Server{enrolment: enrolmentService}
}

func (s *Server) Register(srv *grpc.Server) {
	enrolmentv1.RegisterEnrolmentServiceServer(srv, s)
}

func (s *Server) GiveConsent(ctx context.Context, req *enrolmentv1.GiveConsentRequest) (*enrolmentv1.GiveConsentResponse, error) {
	purposes := make([]domain.ConsentPurpose, len(req.GetPurposes()))
	for i, purpose := range req.GetPurposes() {
		purposes[i] = consentPurposeFromProto[purpose]
	}

	if err := s.enrolment.GiveConsent(ctx, auth.CustomerID(ctx), purposes, req.GetConsentTextVersion()); err != nil {
		return nil, err
	}

	return &enrolmentv1.GiveConsentResponse{}, nil
}

//nolint:revive // the name protoc-gen-go gives the RPC
func (s *Server) SubmitIdDocument(
	ctx context.Context, req *enrolmentv1.SubmitIdDocumentRequest,
) (*enrolmentv1.SubmitIdDocumentResponse, error) {
	// The chip's data is not read yet: checking its signature needs the issuing states'
	// certificates, which we do not hold (tech 0018).
	status, err := s.enrolment.SubmitIDDocument(ctx, auth.CustomerID(ctx), req.GetMrz(), req.GetDocumentImage())
	if err != nil {
		return nil, err
	}

	return &enrolmentv1.SubmitIdDocumentResponse{Status: StepStatusToProto[status]}, nil
}

func (s *Server) SubmitSelfie(ctx context.Context, req *enrolmentv1.SubmitSelfieRequest) (*enrolmentv1.SubmitSelfieResponse, error) {
	status, err := s.enrolment.SubmitSelfie(ctx, auth.CustomerID(ctx), req.GetFrames())
	if err != nil {
		return nil, err
	}

	return &enrolmentv1.SubmitSelfieResponse{Status: StepStatusToProto[status]}, nil
}
