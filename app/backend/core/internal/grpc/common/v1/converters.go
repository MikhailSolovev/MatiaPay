// Package v1 converts the types of matiapay.common.v1, which the contracts of both apps share.
package v1

import (
	"github.com/MikhailSolovev/MatiaPay/app/backend/core/internal/domain"
	commonv1 "github.com/MikhailSolovev/MatiaPay/app/proto/gen/go/matiapay/common/v1"
)

var PaymentStatusToProto = map[domain.PaymentStatus]commonv1.PaymentStatus{
	domain.PaymentStatusAwaitingEvidence:     commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_EVIDENCE,
	domain.PaymentStatusAwaitingConfirmation: commonv1.PaymentStatus_PAYMENT_STATUS_AWAITING_CONFIRMATION,
	domain.PaymentStatusPaid:                 commonv1.PaymentStatus_PAYMENT_STATUS_PAID,
	domain.PaymentStatusDeclined:             commonv1.PaymentStatus_PAYMENT_STATUS_DECLINED,
	domain.PaymentStatusRefunded:             commonv1.PaymentStatus_PAYMENT_STATUS_REFUNDED,
}

func MoneyToProto(money domain.Money) *commonv1.Money {
	return &commonv1.Money{AmountMinor: money.AmountMinor, Currency: money.Currency}
}
