package payments

import (
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

func TestDecide(t *testing.T) {
	thresholds := config.Decision{Accept: 0.6, Reject: 0.4, MinMargin: 0.1, FaceOnlyLimitMinor: 5000}

	tests := []struct {
		name        string
		candidates  []domain.Candidate
		amountMinor int64
		want        domain.Outcome
	}{
		{"nobody enrolled", nil, 1250, domain.OutcomeDecline},
		{"below reject", []domain.Candidate{{UserID: "anna", Score: 0.39}}, 1250, domain.OutcomeDecline},
		{"between reject and accept", []domain.Candidate{{UserID: "anna", Score: 0.59}}, 1250, domain.OutcomeStepUp},
		{"sure match", []domain.Candidate{{UserID: "anna", Score: 0.6}}, 1250, domain.OutcomeApprove},
		{
			"sure match, clear of the runner-up",
			[]domain.Candidate{{UserID: "anna", Score: 0.8}, {UserID: "boris", Score: 0.7}},
			1250, domain.OutcomeApprove,
		},
		{
			"look-alike too close",
			[]domain.Candidate{{UserID: "anna", Score: 0.8}, {UserID: "boris", Score: 0.75}},
			1250, domain.OutcomeStepUp,
		},
		{
			"second template of the same customer is no rival",
			[]domain.Candidate{{UserID: "anna", Score: 0.8}, {UserID: "anna", Score: 0.79}},
			1250, domain.OutcomeApprove,
		},
		{"sure match at the face-only limit", []domain.Candidate{{UserID: "anna", Score: 0.9}}, 5000, domain.OutcomeApprove},
		{"sure match over the face-only limit", []domain.Candidate{{UserID: "anna", Score: 0.9}}, 5001, domain.OutcomeStepUp},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			require.Equal(t, tt.want, decide(thresholds, tt.candidates, tt.amountMinor))
		})
	}
}
