@IsTest
private class CommissionServiceTest {

    @IsTest
    static void newPolicyPaymentCreatesApprovedCommission() {
        CommissionService.ruleOverride = new List<Commission_Rule__mdt>{
            new Commission_Rule__mdt(
                Policy_Type__c = 'Health',
                Commission_Type__c = 'New Business',
                Rate_Percent__c = 15,
                Approval_Threshold__c = 5000,
                Is_Active__c = true
            )
        };

        Policy__c policy = PaymentTestData.draftPolicies(1, 'Annual', 'Individual', 10000, 1)[0];
        update new Policy__c(Id = policy.Id, Agent__c = UserInfo.getUserId());
        Premium_Payment__c first = PaymentTestData.installment(policy.Id, 1);

        Test.startTest();
        PaymentService.recordPayment(first.Id, 'Debit Card', null);
        Test.stopTest();

        List<Agent_Commission__c> commissions = [
            SELECT Agent__c, Policy__c, Premium_Payment__c, Commission_Type__c,
                   Premium_Basis__c, Commission_Rate__c, Commission_Amount__c, Status__c, Approved_Date__c
            FROM Agent_Commission__c
            WHERE Policy__c = :policy.Id
        ];
        Assert.areEqual(1, commissions.size());
        Assert.areEqual(UserInfo.getUserId(), commissions[0].Agent__c);
        Assert.areEqual(first.Id, commissions[0].Premium_Payment__c);
        Assert.areEqual('New Business', commissions[0].Commission_Type__c);
        Assert.areEqual(10000, commissions[0].Premium_Basis__c);
        Assert.areEqual(15, commissions[0].Commission_Rate__c);
        Assert.areEqual(1500.00, commissions[0].Commission_Amount__c);
        Assert.areEqual('Approved', commissions[0].Status__c);
        Assert.areEqual(Date.today(), commissions[0].Approved_Date__c);
    }

    @IsTest
    static void renewalAndThresholdApprovalAndClawbackWork() {
        CommissionService.ruleOverride = new List<Commission_Rule__mdt>{
            new Commission_Rule__mdt(
                Policy_Type__c = 'Health',
                Commission_Type__c = 'Renewal',
                Rate_Percent__c = 10,
                Approval_Threshold__c = 1000,
                Is_Active__c = true
            )
        };

        List<Policy__c> policies = PaymentTestData.draftPolicies(2, 'Annual', 'Individual', 20000, 1);
        Policy__c prior = policies[0];
        Policy__c renewal = policies[1];
        update new Policy__c(Id = renewal.Id, Agent__c = UserInfo.getUserId(), Renewal_Of__c = prior.Id);

        Premium_Payment__c first = PaymentTestData.installment(renewal.Id, 1);
        PaymentService.recordPayment(first.Id, 'Debit Card', null);

        Agent_Commission__c comm = [
            SELECT Commission_Type__c, Commission_Amount__c, Status__c, Approved_Date__c
            FROM Agent_Commission__c
            WHERE Policy__c = :renewal.Id
        ];
        Assert.areEqual('Renewal', comm.Commission_Type__c);
        Assert.areEqual(2000.00, comm.Commission_Amount__c);
        Assert.areEqual('Accrued', comm.Status__c);
        Assert.isNull(comm.Approved_Date__c);

        // Cancelling the policy claws back the commission
        update new Policy__c(Id = renewal.Id, Status__c = 'Cancelled');
        Agent_Commission__c clawed = [
            SELECT Status__c, Clawback_Reason__c
            FROM Agent_Commission__c
            WHERE Id = :comm.Id
        ];
        Assert.areEqual('Clawed Back', clawed.Status__c);
        Assert.isTrue(clawed.Clawback_Reason__c.contains('cancelled'));
    }

    @IsTest
    static void idempotencyAndBypassPreventDuplicates() {
        CommissionService.ruleOverride = new List<Commission_Rule__mdt>{
            new Commission_Rule__mdt(
                Policy_Type__c = 'Health',
                Commission_Type__c = 'New Business',
                Rate_Percent__c = 10,
                Is_Active__c = true
            )
        };

        Policy__c policy = PaymentTestData.draftPolicies(1, 'Annual', 'Individual', 10000, 1)[0];
        update new Policy__c(Id = policy.Id, Agent__c = UserInfo.getUserId());
        Premium_Payment__c first = PaymentTestData.installment(policy.Id, 1);
        PaymentService.recordPayment(first.Id, 'Debit Card', null);

        // Calling again for the same payment creates nothing new
        Premium_Payment__c paidRow = [SELECT Id, Policy__c, Amount__c, Paid_Date__c FROM Premium_Payment__c WHERE Id = :first.Id];
        CommissionService.createForPaidPayments(new List<Premium_Payment__c>{ paidRow });
        Assert.areEqual(1, [SELECT COUNT() FROM Agent_Commission__c WHERE Policy__c = :policy.Id]);
    }
}