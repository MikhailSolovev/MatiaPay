package face

import (
	"context"

	"google.golang.org/grpc"

	facev1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/backend/face/v1"
)

// ExternalClient is the part of the face service's gRPC client that Client calls. Tests of
// the whole service replace it, and nothing closer to our own code, with a mock.
type ExternalClient interface {
	Analyze(context.Context, *facev1.AnalyzeRequest, ...grpc.CallOption) (*facev1.AnalyzeResponse, error)
}
