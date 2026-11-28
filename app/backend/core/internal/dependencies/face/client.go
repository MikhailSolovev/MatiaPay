// Package face is the client of the face service, matiapay.backend.face.v1.FaceService.
package face

import (
	"context"
	"fmt"

	"go.uber.org/fx"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/status"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

type Client struct {
	client ExternalClient
}

func New(client ExternalClient) *Client {
	return &Client{client: client}
}

func NewExternalClient(lc fx.Lifecycle, cfg *config.AppConfig) (ExternalClient, error) {
	// No TLS: the face service has no public address, only the private network reaches it (tech 0012).
	conn, err := grpc.NewClient(cfg.Face.Addr, grpc.WithTransportCredentials(insecure.NewCredentials()))
	if err != nil {
		return nil, fmt.Errorf("failed create grpc conn to face: %w", err)
	}

	lc.Append(fx.StopHook(conn.Close))

	return facev1.NewFaceServiceClient(conn), nil
}

// Analyze finds every face in the frame, with its embedding, liveness score and,
// when the frame has a depth map, depth score.
func (c *Client) Analyze(ctx context.Context, frame domain.Frame) (*domain.FaceAnalysis, error) {
	image := &facev1.Image{Data: frame.JPEG}
	if frame.Depth != nil {
		image.Depth = &commonv1.DepthMap{Width: frame.Depth.Width, Height: frame.Depth.Height, Data: frame.Depth.Data}
	}

	response, err := c.client.Analyze(ctx, &facev1.AnalyzeRequest{Images: []*facev1.Image{image}, CheckLiveness: true})
	if err != nil {
		if domainErr, ok := grpcCodesToDomainError[status.Code(err)]; ok {
			return nil, fmt.Errorf("%w: %s", domainErr, status.Convert(err).Message())
		}

		// Not wrapped: the face service's own status must not become our answer to the app.
		return nil, fmt.Errorf("face analyze: %s: %s", status.Code(err), status.Convert(err).Message())
	}

	if len(response.GetResults()) != 1 {
		return nil, fmt.Errorf("face analyze: %d results for one image", len(response.GetResults()))
	}

	analysis := &domain.FaceAnalysis{
		EmbeddingModel: response.GetEmbeddingModel(),
		LivenessModel:  response.GetLivenessModel(),
	}
	for _, face := range response.GetResults()[0].GetFaces() {
		analysis.Faces = append(analysis.Faces, domain.Face{
			Embedding:     face.GetEmbedding(),
			LivenessScore: face.LivenessScore,
			DepthScore:    face.DepthScore,
		})
	}

	return analysis, nil
}
