@IsTest
private class ClaimTriggerHandlerTest {

    private static List<Policy__c> createPolicies(Integer count) {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        return TestDataFactory.createPolicies(count, acc.Id, 'Health', true);
    }

    @IsTest
    static void newClaimIsScoredAutomatically() {
        List<Policy__c> policies = createPolicies(1);
        Test.setMock(HttpCalloutMock.class, new FraudApiMock());

        Test.startTest();
        Claim__c claim = TestDataFactory.createClaims(policies, true)[0];
        Test.stopTest();

        Assert.areEqual(42.5, [SELECT Fraud_Score__c FROM Claim__c WHERE Id = :claim.Id].Fraud_Score__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Success']);
    }

    @IsTest
    static void twoHundredClaimsQueueOneJob() {
        List<Policy__c> policies = createPolicies(200);
        Test.setMock(HttpCalloutMock.class, new FraudApiMock());

        Test.startTest();
        TestDataFactory.createClaims(policies, true);
        Assert.areEqual(1, Limits.getQueueableJobs());
        Test.stopTest();
    }

    @IsTest
    static void bypassFlagStopsTheJob() {
        List<Policy__c> policies = createPolicies(1);
        Test.setMock(HttpCalloutMock.class, new FraudApiMock());
        TriggerHandler.bypass('ClaimTriggerHandler');

        Test.startTest();
        TestDataFactory.createClaims(policies, true);
        Assert.areEqual(0, Limits.getQueueableJobs());
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void customSettingBypassStopsTheJob() {
        List<Policy__c> policies = createPolicies(1);
        Trigger_Settings__c settings = Trigger_Settings__c.getOrgDefaults();
        settings.Bypass_Claim_Trigger__c = true;
        upsert settings;

        Test.startTest();
        TestDataFactory.createClaims(policies, true);
        Assert.areEqual(0, Limits.getQueueableJobs());
        Test.stopTest();
    }
}
