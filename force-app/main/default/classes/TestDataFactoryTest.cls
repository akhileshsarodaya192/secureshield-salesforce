@IsTest
private class TestDataFactoryTest {

    @IsTest
    static void createsBulkRelatedRecords() {
        List<Account> accounts = TestDataFactory.createAccounts(1, true);

        Test.startTest();
        List<Policy__c> policies = TestDataFactory.createPolicies(200, accounts[0].Id, 'Health', true);
        TestDataFactory.createCoverages(policies, true);
        TestDataFactory.createClaims(policies, true);
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Policy__c]);
        Assert.areEqual(200, [SELECT COUNT() FROM Coverage__c]);
        Assert.areEqual(200, [SELECT COUNT() FROM Claim__c]);
    }

    @IsTest
    static void createsMotorRecords() {
        List<Account> accounts = TestDataFactory.createAccounts(1, true);
        List<Policy__c> policies = TestDataFactory.createPolicies(5, accounts[0].Id, 'Motor', true);
        List<Coverage__c> coverages = TestDataFactory.createCoverages(policies, true);

        Assert.areEqual(5, coverages.size());
        Assert.areEqual('Own Damage', coverages[0].Coverage_Type__c);
    }
}