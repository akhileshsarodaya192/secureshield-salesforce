@IsTest
private class CommissionControllerTest {

    private static Policy__c policyWithCommissions() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
        List<Agent_Commission__c> commissions = new List<Agent_Commission__c>();
        for (String status : new List<String>{ 'Accrued', 'Approved', 'Approved' }) {
            commissions.add(new Agent_Commission__c(
                Agent__c = UserInfo.getUserId(), Policy__c = policy.Id, Commission_Type__c = 'New Business',
                Premium_Basis__c = 1000, Commission_Rate__c = 15, Commission_Amount__c = 150,
                Period_Month__c = Date.today().toStartOfMonth(), Status__c = status));
        }
        insert commissions;
        return policy;
    }

    @IsTest
    static void policySummaryTotalsByStatus() {
        Policy__c policy = policyWithCommissions();
        CommissionController.Summary summary = CommissionController.getSummary(policy.Id);
        Assert.areEqual(150, summary.accruedTotal);
        Assert.areEqual(300, summary.approvedTotal);
        Assert.areEqual(0, summary.paidTotal);
        Assert.areEqual(1, summary.months.size());
        Assert.areEqual(450, summary.months[0].amount);
        Assert.areEqual(3, summary.rows.size());
        Assert.areEqual('Commission on this policy', summary.scope);
    }

    @IsTest
    static void agentSummaryCoversTheSignedInAgent() {
        policyWithCommissions();
        CommissionController.Summary summary = CommissionController.getSummary(null);
        Assert.areEqual(3, summary.rows.size());
        Assert.areEqual('My commission', summary.scope);
    }

    @IsTest
    static void changeStatusApprovesAndPays() {
        Policy__c policy = policyWithCommissions();
        Agent_Commission__c accrued = [SELECT Id FROM Agent_Commission__c WHERE Policy__c = :policy.Id AND Status__c = 'Accrued'];
        CommissionController.changeStatus(accrued.Id, 'Approved');
        CommissionController.changeStatus(accrued.Id, 'Paid');
        Assert.areEqual('Paid', [SELECT Status__c FROM Agent_Commission__c WHERE Id = :accrued.Id].Status__c);
    }

    @IsTest
    static void invalidChangesAreRejectedWithAMessage() {
        Policy__c policy = policyWithCommissions();
        Agent_Commission__c accrued = [SELECT Id FROM Agent_Commission__c WHERE Policy__c = :policy.Id AND Status__c = 'Accrued'];
        try {
            CommissionController.changeStatus(accrued.Id, 'Paid');
            Assert.fail('Accrued cannot be paid directly');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('approved'), e.getMessage());
        }
        try {
            CommissionController.changeStatus(accrued.Id, 'Clawed Back');
            Assert.fail('Clawback is not allowed here');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('cannot be set'), e.getMessage());
        }
    }
}
