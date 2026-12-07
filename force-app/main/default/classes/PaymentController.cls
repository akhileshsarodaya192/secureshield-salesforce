public with sharing class PaymentController {

    @AuraEnabled(cacheable=true)
    public static PaymentService.ScheduleView getSchedule(Id policyId) {
        try {
            return PaymentService.getSchedule(policyId);
        } catch (PaymentService.PaymentException e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static PaymentService.PaymentResult recordPayment(Id paymentId, String paymentMethod, String reference) {
        try {
            return PaymentService.recordPayment(paymentId, paymentMethod, reference);
        } catch (PaymentService.PaymentException e) {
            throw toAuraException(e);
        }
    }

    private static AuraHandledException toAuraException(Exception e) {
        AuraHandledException aura = new AuraHandledException(e.getMessage());
        aura.setMessage(e.getMessage());
        return aura;
    }
}
