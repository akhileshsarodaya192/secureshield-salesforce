@IsTest
private class RenewalServiceTest {

    @IsTest
    static void batchCreatesAndUpdatesTrackersWithClaimFreeDiscount() {
        List<Policy__c> policies = PaymentTestData.draftPolicies(2, 'Annual', 'Individual', 10000, 1);
        Date today = Date.today();
        update new List<Policy__c>{
            new Policy__c(Id = policies[0].Id, Status__c = 'Active', End_Date__c = today.addDays(25), Claims_Count__c = 0),
            new Policy__c(Id = policies[1].Id, Status__c = 'Active', End_Date__c = today.addDays(5), Claims_Count__c = 2)
        };

        Test.startTest();
        Database.executeBatch(new RenewalTrackerBatch(today), 200);
        Test.stopTest();

        Map<Id, Renewal_Tracker__c> byPolicy = new Map<Id, Renewal_Tracker__c>();
        for (Renewal_Tracker__c t : [
            SELECT Policy__c, Renewal_Due_Date__c, Renewal_Premium__c, Status__c,
                   Reminder_30_Day_Sent__c, Reminder_15_Day_Sent__c, Reminder_7_Day_Sent__c, Lapse_Risk_Band__c
            FROM Renewal_Tracker__c
        ]) {
            byPolicy.put(t.Policy__c, t);
        }

        Assert.areEqual(2, byPolicy.size());
        Renewal_Tracker__c t0 = byPolicy.get(policies[0].Id);
        Assert.areEqual(today.addDays(26), t0.Renewal_Due_Date__c);
        Assert.areEqual(9500.00, t0.Renewal_Premium__c, 'Claim-free policy gets 5% renewal discount');
        Assert.areEqual('Reminder Sent', t0.Status__c);
        Assert.isTrue(t0.Reminder_30_Day_Sent__c);
        Assert.isFalse(t0.Reminder_15_Day_Sent__c);

        Renewal_Tracker__c t1 = byPolicy.get(policies[1].Id);
        Assert.areEqual(10000.00, t1.Renewal_Premium__c);
        Assert.isTrue(t1.Reminder_7_Day_Sent__c);
        Assert.areEqual('High', t1.Lapse_Risk_Band__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void renewPolicyClonesMembersGrantsNcbAndPaysRenewalCommission() {
        CommissionService.ruleOverride = new List<Commission_Rule__mdt>{
            new Commission_Rule__mdt(
                Policy_Type__c = 'Health',
                Commission_Type__c = 'Renewal',
                Rate_Percent__c = 10,
                Approval_Threshold__c = 5000,
                Is_Active__c = true
            )
        };

        Policy__c prior = PaymentTestData.draftPolicies(1, 'Annual', 'Individual', 10000, 1)[0];
        update new Policy__c(
            Id = prior.Id,
            Status__c = 'Active',
            Agent__c = UserInfo.getUserId(),
            End_Date__c = Date.today().addDays(10),
            Claims_Count__c = 0,
            No_Claim_Bonus_Percent__c = 10
        );
        insert new Coverage__c(
            Policy__c = prior.Id,
            //Policy_Type__c = 'Health',
            Coverage_Type__c = 'Hospitalization',
            Coverage_Amount__c = 300000,
            Waiting_Period_Days__c = 30,
            Is_Active__c = true
        );

        Renewal_Tracker__c tracker = RenewalService.buildTracker(
            [SELECT Id, End_Date__c, Annual_Premium__c, Claims_Count__c, Payment_Frequency__c FROM Policy__c WHERE Id = :prior.Id],
            null,
            Date.today()
        );
        insert tracker;

        Test.startTest();
        Id renewedId = RenewalService.renewPolicy(tracker.Id);
        Premium_Payment__c inst1 = PaymentTestData.installment(renewedId, 1);
        PaymentService.recordPayment(inst1.Id, 'Debit Card', null);
        Test.stopTest();

        Policy__c renewed = [
            SELECT Status__c, Renewal_Of__c, No_Claim_Bonus_Percent__c, Annual_Premium__c
            FROM Policy__c
            WHERE Id = :renewedId
        ];
        Assert.areEqual('Active', renewed.Status__c);
        Assert.areEqual(prior.Id, renewed.Renewal_Of__c);
        Assert.areEqual(20, renewed.No_Claim_Bonus_Percent__c, 'NCB increases by +10% after claim-free year');
        Assert.areEqual(9500.00, renewed.Annual_Premium__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Insured_Party__c WHERE Policy__c = :renewedId]);
        Assert.areEqual(1, [SELECT COUNT() FROM Coverage__c WHERE Policy__c = :renewedId AND Waiting_Period_Days__c = 0]);
        Assert.areEqual('Renewed', [SELECT Status__c FROM Renewal_Tracker__c WHERE Id = :tracker.Id].Status__c);

        Agent_Commission__c comm = [
            SELECT Commission_Type__c, Commission_Amount__c, Status__c
            FROM Agent_Commission__c
            WHERE Policy__c = :renewedId
        ];
        Assert.areEqual('Renewal', comm.Commission_Type__c);
        Assert.areEqual(950.00, comm.Commission_Amount__c);
        Assert.areEqual('Approved', comm.Status__c);
    }

    @IsTest
    static void schedulerAndInvalidTrackerAreHandled() {
     Test.startTest();
     String jobId = RenewalTrackerScheduler.schedule();
     Test.stopTest();
     Assert.isNotNull(jobId);

     try {
         RenewalService.renewPolicy(null);
         Assert.fail('Expected RenewalException');
     } catch (RenewalService.RenewalException e) {
         Assert.areEqual('Renewal tracker not found.', e.getMessage());
     }
 }
}