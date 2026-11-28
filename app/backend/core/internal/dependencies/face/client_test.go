package face_test

import (
	"errors"
	"testing"

	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/dependencies/face/mocks"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

func TestClient_Analyze(t *testing.T) {
	liveness, depth := float32(0.9), float32(0.8)

	tests := []struct {
		name     string
		response *facev1.AnalyzeResponse
		err      error
		want     *domain.FaceAnalysis
		wantErr  string
		// wantEvidenceInvalid: the error is the app's mistake, not a failure of ours.
		wantEvidenceInvalid bool
	}{
		{
			name: "one face",
			response: &facev1.AnalyzeResponse{
				Results: []*facev1.ImageResult{{Faces: []*facev1.Face{
					{Embedding: []float32{0.6, 0.8}, LivenessScore: &liveness, DepthScore: &depth},
				}}},
				EmbeddingModel: "arcface",
				LivenessModel:  "minifas",
			},
			want: &domain.FaceAnalysis{
				Faces:          []domain.Face{{Embedding: []float32{0.6, 0.8}, LivenessScore: &liveness, DepthScore: &depth}},
				EmbeddingModel: "arcface",
				LivenessModel:  "minifas",
			},
		},
		{
			name:                "the face service cannot read the frame",
			err:                 status.Error(codes.InvalidArgument, "images[0].data: not a JPEG or PNG"),
			wantErr:             "evidence is not valid: images[0].data: not a JPEG or PNG",
			wantEvidenceInvalid: true,
		},
		{
			name:    "the face service is down",
			err:     status.Error(codes.Unavailable, "connection refused"),
			wantErr: "face analyze: Unavailable: connection refused",
		},
		{
			name:     "no result for the frame",
			response: &facev1.AnalyzeResponse{},
			wantErr:  "face analyze: 0 results for one image",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			// Given a face service that answers the frame, with liveness asked for.
			external := mocks.NewMockExternalClient(t)
			external.EXPECT().
				Analyze(mock.Anything, mock.MatchedBy(func(request *facev1.AnalyzeRequest) bool {
					return proto.Equal(&facev1.AnalyzeRequest{
						Images: []*facev1.Image{{
							Data: []byte("frame"), Depth: &commonv1.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}},
						}},
						CheckLiveness: true,
					}, request)
				})).
				Return(tt.response, tt.err).Once()

			// When the frame is analysed.
			got, err := face.New(external).Analyze(t.Context(), domain.Frame{
				JPEG: []byte("frame"), Depth: &domain.DepthMap{Width: 1, Height: 1, Data: []byte{0, 0}},
			})

			// Then the caller gets the faces, or an error that is never the face service's own status.
			if tt.wantErr != "" {
				require.EqualError(t, err, tt.wantErr)
				require.Equal(t, tt.wantEvidenceInvalid, errors.Is(err, domain.ErrEvidenceInvalid))

				_, isStatus := status.FromError(err)
				require.False(t, isStatus)

				return
			}

			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}
