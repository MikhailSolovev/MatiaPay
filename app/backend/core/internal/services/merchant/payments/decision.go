package payments

import (
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/config"
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
)

// decide is the last step of the payment decision: who the payer is, and how sure we are.
// candidates are the closest enrolled faces, best first.
func decide(thresholds config.Decision, candidates []domain.Candidate, amountMinor int64) domain.Outcome {
	if len(candidates) == 0 || candidates[0].Score < thresholds.Reject {
		return domain.OutcomeDecline
	}

	// The gap to the closest other customer; a second template of the same customer is no rival.
	margin := candidates[0].Score
	if len(candidates) > 1 && candidates[1].UserID != candidates[0].UserID {
		margin -= candidates[1].Score
	}

	if candidates[0].Score >= thresholds.Accept && margin >= thresholds.MinMargin && amountMinor <= thresholds.FaceOnlyLimitMinor {
		return domain.OutcomeApprove
	}

	// Probably them, not surely, or the amount is large: the payer confirms on their own phone.
	return domain.OutcomeStepUp
}
