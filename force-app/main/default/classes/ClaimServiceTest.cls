@IsTest
private class ClaimServiceTest {

    private static Policy__c createActivePolicyWithCoverage() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Annual', 'Individual', 12000, 1)[0];
        Date start = Date.today().addDays(-60);
        update new Policy__c(
            Id = policy.Id,
            Status__c = 'Active',
            Start_Date__c = start,
            End_Date__c = start.addYears(1).addDays(-1),
            Sum_Insured__c = 500000
        );
        insert new Coverage__c(
            Policy__c = policy.Id,
            Coverage_Type__c = 'Hospitalization',
            Coverage_Amount__c = 200000,
            Deductible__c = 5000,
            Co_Pay_Percent__c = 10,
            Waiting_Period_Days__c = 30,
            Is_Active__c = true
        );
        return policy;
    }

    @IsTest
    static void intakeBlocksDraftPolicyAndOutOfWindowIncident() {
        Policy__c draft = PaymentTestData.draftPolicies(1, 'Annual', 'Individual', 10000, 1)[0];
        Database.SaveResult srDraft = Database.insert(new Claim__c(
            Policy__c = draft.Id,
            Claim_Type__c = 'Reimbursement',
            Incident_Date__c = Date.today(),
            Claimed_Amount__c = 15000
        ), false);
        Assert.isFalse(srDraft.isSuccess());
        Assert.isTrue(srDraft.getErrors()[0].getMessage().contains('Active policy'));

        Policy__c active = createActivePolicyWithCoverage();
        Database.SaveResult srOutside = Database.insert(new Claim__c(
            Policy__c = active.Id,
            Claim_Type__c = 'Reimbursement',
            Incident_Date__c = Date.today().addYears(-2),
            Claimed_Amount__c = 15000
        ), false);
        Assert.isFalse(srOutside.isSuccess());
        Assert.isTrue(srOutside.getErrors()[0].getMessage().contains('coverage period'));
    }

    @IsTest
    static void adjudicateAndSettleUpdatesPolicyTotals() {
        Policy__c policy = createActivePolicyWithCoverage();
        Coverage__c cov = [SELECT Id FROM Coverage__c WHERE Policy__c = :policy.Id LIMIT 1];

        Claim__c claim = new Claim__c(
            Policy__c = policy.Id,
            Coverage__c = cov.Id,
            Claim_Type__c = 'Reimbursement',
            Incident_Date__c = Date.today().addDays(-5),
            Claimed_Amount__c = 55000
        );
        insert claim;

        // Recommended: (55,000 - 5,000 deductible) * 90% = 45,000
        ClaimController.ClaimSummary summary = ClaimController.getClaimDetails(claim.Id);
        Assert.areEqual(45000.00, summary.recommendedAmount);

        Test.startTest();
        ClaimController.ClaimSummary approved = ClaimController.adjudicate(claim.Id, 'Approved', null, null, false);
        Assert.areEqual('Approved', approved.claim.Status__c);
        Assert.areEqual(45000.00, approved.claim.Approved_Amount__c);

        ClaimController.ClaimSummary paid = ClaimController.settle(claim.Id, Date.today());
        Test.stopTest();

        Assert.areEqual('Paid', paid.claim.Status__c);
        Assert.areEqual(Date.today(), paid.claim.Settlement_Date__c);

        Policy__c refreshed = [
            SELECT Claims_Count__c, Total_Claimed__c, Remaining_Sum_Insured__c
            FROM Policy__c
            WHERE Id = :policy.Id
        ];
        Assert.areEqual(1, refreshed.Claims_Count__c);
        Assert.areEqual(45000.00, refreshed.Total_Claimed__c);
        Assert.areEqual(455000.00, refreshed.Remaining_Sum_Insured__c);
    }

    @IsTest
    static void highFraudScoreRequiresSeniorOverrideAndRejectionClearsCount() {
        Policy__c policy = createActivePolicyWithCoverage();
        Claim__c claim = new Claim__c(
            Policy__c = policy.Id,
            Claim_Type__c = 'Reimbursement',
            Incident_Date__c = Date.today().addDays(-2),
            Claimed_Amount__c = 20000,
            Fraud_Score__c = 85
        );
        insert claim;

        // Without override, high fraud score blocks approval
        try {
            ClaimController.adjudicate(claim.Id, 'Approved', 15000, null, false);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Senior Adjuster override'));
        }

        // With senior override, approval succeeds
        ClaimController.ClaimSummary approved = ClaimController.adjudicate(claim.Id, 'Approved', 15000, null, true);
        Assert.areEqual('Approved', approved.claim.Status__c);

        // Second claim is rejected -> Claims_Count__c stays 1 (rejected claims are excluded)
        Claim__c secondClaim = new Claim__c(
            Policy__c = policy.Id,
            Claim_Type__c = 'Reimbursement',
            Incident_Date__c = Date.today().addDays(-1),
            Claimed_Amount__c = 10000
        );
        insert secondClaim;
        Assert.areEqual(2, [SELECT Claims_Count__c FROM Policy__c WHERE Id = :policy.Id].Claims_Count__c);

        ClaimController.ClaimSummary rejected = ClaimController.adjudicate(secondClaim.Id, 'Rejected', null, 'Suspected Fraud', false);
        Assert.areEqual('Rejected', rejected.claim.Status__c);
        Assert.areEqual(1, [SELECT Claims_Count__c FROM Policy__c WHERE Id = :policy.Id].Claims_Count__c);
    }
}