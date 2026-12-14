@IsTest
private class AgentCommissionTriggerHandlerTest {

    private static Agent_Commission__c create(String status) {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
        Agent_Commission__c commission = new Agent_Commission__c(
            Agent__c = UserInfo.getUserId(), Policy__c = policy.Id, Commission_Type__c = 'New Business',
            Premium_Basis__c = 1000, Commission_Rate__c = 15, Commission_Amount__c = 150,
            Period_Month__c = Date.today().toStartOfMonth(), Status__c = status);
        insert commission;
        return commission;
    }

    private static Agent_Commission__c reload(Id id) {
        return [SELECT Status__c, Approved_Date__c, Paid_Date__c, Clawback_Reason__c FROM Agent_Commission__c WHERE Id = :id];
    }

    @IsTest
    static void approvalAndPaymentStampTheirDates() {
        Agent_Commission__c commission = create('Accrued');
        update new Agent_Commission__c(Id = commission.Id, Status__c = 'Approved');
        Assert.areEqual(Date.today(), reload(commission.Id).Approved_Date__c);

        update new Agent_Commission__c(Id = commission.Id, Status__c = 'Paid');
        Agent_Commission__c paid = reload(commission.Id);
        Assert.areEqual('Paid', paid.Status__c);
        Assert.areEqual(Date.today(), paid.Paid_Date__c);
    }

    @IsTest
    static void insertAsApprovedStampsApprovedDate() {
        Assert.areEqual(Date.today(), reload(create('Approved').Id).Approved_Date__c);
    }

    @IsTest
    static void accruedCannotBePaidDirectly() {
        Agent_Commission__c commission = create('Accrued');
        try {
            update new Agent_Commission__c(Id = commission.Id, Status__c = 'Paid');
            Assert.fail('Expected the update to be blocked');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('must be approved'), e.getMessage());
        }
        Assert.areEqual('Accrued', reload(commission.Id).Status__c);
    }

    @IsTest
    static void clawbackNeedsAReasonAndIsFinal() {
        Agent_Commission__c commission = create('Approved');
        try {
            update new Agent_Commission__c(Id = commission.Id, Status__c = 'Clawed Back');
            Assert.fail('Expected the reason to be required');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('reason'), e.getMessage());
        }

        update new Agent_Commission__c(Id = commission.Id, Status__c = 'Clawed Back', Clawback_Reason__c = 'Policy cancelled');
        try {
            update new Agent_Commission__c(Id = commission.Id, Status__c = 'Approved');
            Assert.fail('Clawed Back is final');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('cannot be changed'), e.getMessage());
        }
    }

    @IsTest
    static void bulkApprovalWorks() {
        List<Policy__c> policies = PaymentTestData.draftPolicies(20, 'Monthly', 'Individual', 12000, 1);
        List<Agent_Commission__c> commissions = new List<Agent_Commission__c>();
        for (Policy__c policy : policies) {
            commissions.add(new Agent_Commission__c(
                Agent__c = UserInfo.getUserId(), Policy__c = policy.Id, Commission_Type__c = 'New Business',
                Premium_Basis__c = 1000, Commission_Rate__c = 15, Commission_Amount__c = 150,
                Period_Month__c = Date.today().toStartOfMonth(), Status__c = 'Accrued'));
        }
        insert commissions;
        for (Agent_Commission__c commission : commissions) {
            commission.Status__c = 'Approved';
        }
        update commissions;
        Assert.areEqual(20, [SELECT COUNT() FROM Agent_Commission__c WHERE Status__c = 'Approved' AND Approved_Date__c = :Date.today()]);
    }
}
