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
    static void createsFamilyFloaterWithMembers() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(1, acc.Id, 'Health', 'Family Floater', true);

        TestDataFactory.createMembers(policies, 3, true);

        Policy__c p = [
            SELECT Cover_Type__c, Plan_Tier__c, Members_Count__c
            FROM Policy__c WHERE Id = :policies[0].Id
        ];
        Assert.areEqual('Family Floater', p.Cover_Type__c);
        Assert.areEqual('Gold', p.Plan_Tier__c);
        Assert.areEqual(3, p.Members_Count__c);
    }

    @IsTest
    static void createsActivePoliciesWithoutMembers() {
        // Possible only because the factory bypasses the member-count validation rules
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(3, acc.Id, 'Health', false);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }
        insert policies;

        Assert.areEqual(3, [SELECT COUNT() FROM Policy__c WHERE Status__c = 'Active']);
    }

    @IsTest
    static void rejectsNonHealthPolicyType() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        try {
            TestDataFactory.createPolicies(1, acc.Id, 'Motor', false);
            Assert.fail('Expected TestDataException');
        } catch (TestDataFactory.TestDataException e) {
            Assert.isTrue(e.getMessage().contains('Health only'));
        }
    }

    @IsTest
    static void rejectsInvalidMemberCount() {
        try {
            TestDataFactory.createMembers(new List<Policy__c>(), 0, false);
            Assert.fail('Expected TestDataException');
        } catch (TestDataFactory.TestDataException e) {
            Assert.isTrue(e.getMessage().contains('between 1 and 6'));
        }
    }
}
