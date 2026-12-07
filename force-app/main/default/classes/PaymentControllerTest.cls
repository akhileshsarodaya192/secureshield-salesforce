@IsTest
private class PaymentControllerTest {

    @IsTest
    static void screenCanLoadTheScheduleAndRecordAPayment() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Quarterly', 'Individual', 12000, 1)[0];

        PaymentService.ScheduleView view = PaymentController.getSchedule(policy.Id);
        Assert.areEqual(1, view.totalCount);
        Assert.isTrue(view.canPay);

        PaymentService.PaymentResult result = PaymentController.recordPayment(view.nextPaymentId, 'UPI', 'UTR-1');
        Assert.isTrue(result.policyActivated);
        Assert.areEqual(3, result.instalmentsLeft);
        Assert.areEqual(4, PaymentController.getSchedule(policy.Id).totalCount);
    }

    @IsTest
    static void refusalsReachTheScreenAsReadableErrors() {
        try {
            PaymentController.recordPayment(null, 'UPI', 'UTR-1');
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.areEqual('Payment not found.', e.getMessage());
        }
        try {
            PaymentController.getSchedule(null);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.areEqual('Policy not found.', e.getMessage());
        }
    }
}
