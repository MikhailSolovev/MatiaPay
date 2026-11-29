package v1

import (
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	common "github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/grpc/common/v1"
	paymentsv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/client/merchant/payments/v1"
)

var (
	declineReasonToProto = map[domain.DeclineReason]paymentsv1.DeclineReason{
		domain.DeclineReasonNotRecognised:   paymentsv1.DeclineReason_DECLINE_REASON_NOT_RECOGNISED,
		domain.DeclineReasonExpired:         paymentsv1.DeclineReason_DECLINE_REASON_EXPIRED,
		domain.DeclineReasonRejectedByPayer: paymentsv1.DeclineReason_DECLINE_REASON_REJECTED_BY_PAYER,
		domain.DeclineReasonCardDeclined:    paymentsv1.DeclineReason_DECLINE_REASON_CARD_DECLINED,
	}

	gestureToProto = map[domain.Gesture]paymentsv1.Gesture{
		domain.GestureThumbUp:    paymentsv1.Gesture_GESTURE_THUMB_UP,
		domain.GestureVictory:    paymentsv1.Gesture_GESTURE_VICTORY,
		domain.GestureOpenPalm:   paymentsv1.Gesture_GESTURE_OPEN_PALM,
		domain.GesturePointingUp: paymentsv1.Gesture_GESTURE_POINTING_UP,
	}

	gestureFromProto = map[paymentsv1.Gesture]domain.Gesture{
		paymentsv1.Gesture_GESTURE_THUMB_UP:    domain.GestureThumbUp,
		paymentsv1.Gesture_GESTURE_VICTORY:     domain.GestureVictory,
		paymentsv1.Gesture_GESTURE_OPEN_PALM:   domain.GestureOpenPalm,
		paymentsv1.Gesture_GESTURE_POINTING_UP: domain.GesturePointingUp,
	}
)

func paymentToProto(payment *domain.Payment) *paymentsv1.Payment {
	return &paymentsv1.Payment{
		Id:            payment.ID,
		Amount:        common.MoneyToProto(payment.Amount),
		Status:        common.PaymentStatusToProto[payment.Status],
		DeclineReason: declineReasonToProto[payment.DeclineReason],
		// Empty until the payer is known for sure: see domain.Payment.
		CustomerDisplayName: payment.CustomerDisplayName,
		CreatedAt:           timestamppb.New(payment.CreatedAt),
	}
}

// evidenceFromProto expects an evidence that passed the rules of its contract.
func evidenceFromProto(evidence *paymentsv1.PaymentEvidence) *domain.Evidence {
	frames := make([]domain.Frame, len(evidence.GetFrames()))
	for i, frame := range evidence.GetFrames() {
		frames[i].JPEG = frame.GetJpeg()

		if depth := frame.GetDepth(); depth != nil {
			frames[i].Depth = &domain.DepthMap{Width: depth.GetWidth(), Height: depth.GetHeight(), Data: depth.GetData()}
		}
	}

	return &domain.Evidence{
		Frames:       frames,
		Gesture:      gestureFromProto[evidence.GetGesture()],
		GestureScore: evidence.GetGestureScore(),
	}
}
