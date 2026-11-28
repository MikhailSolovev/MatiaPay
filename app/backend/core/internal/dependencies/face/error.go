package face

import (
	"google.golang.org/grpc/codes"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

// What an answer code of the face service means to us. Any other code is a failure of our own.
var grpcCodesToDomainError = map[codes.Code]error{
	// The face service could not read the image: the app's mistake.
	codes.InvalidArgument: domain.ErrEvidenceInvalid,
}
