@IsTest
private class PolicyTriggerHandlerTest {

    @IsTest
    static void defaultsStatusToDraft() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        Policy__c p = TestDataFactory.createPolicies(1, acc.Id, 'Health', false)[0];
        p.Status__c = null;

        insert p;

        Assert.areEqual('Draft', [SELECT Status__c FROM Policy__c WHERE Id = :p.Id].Status__c);
    }

    @IsTest
    static void blocksEndDateBeforeStartDate() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        Policy__c p = TestDataFactory.createPolicies(1, acc.Id, 'Health', false)[0];
        p.End_Date__c = p.Start_Date__c.addDays(-1);

        Database.SaveResult result = Database.insert(p, false);

        Assert.isFalse(result.isSuccess());
        Assert.isTrue(result.getErrors()[0].getMessage().contains('End date must be after'));
    }

    @IsTest
    static void blocksReactivatingCancelledPolicy() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        Policy__c p = TestDataFactory.createPolicies(1, acc.Id, 'Health', true)[0];
        p.Status__c = 'Cancelled';
        update p;

        p.Status__c = 'Active';
        Database.SaveResult result = Database.update(p, false);

        Assert.isFalse(result.isSuccess());
        Assert.isTrue(result.getErrors()[0].getMessage().contains('cannot be made Active again'));
    }

    @IsTest
    static void bulkInsertUpdatesAccountTotals() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(200, acc.Id, 'Health', false);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }

        Test.startTest();
        insert policies;
        Test.stopTest();

        Account result = [SELECT Active_Policy_Count__c, Total_Active_Premium__c FROM Account WHERE Id = :acc.Id];
        Assert.areEqual(200, result.Active_Policy_Count__c);
        Assert.areEqual(2400000, result.Total_Active_Premium__c); // 200 x 12000
    }

    @IsTest
    static void updatingStatusRecalculatesTotals() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(10, acc.Id, 'Health', true);

        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }
        update policies;

        Assert.areEqual(10, [SELECT Active_Policy_Count__c FROM Account WHERE Id = :acc.Id].Active_Policy_Count__c);

        delete policies[0];
        Assert.areEqual(9, [SELECT Active_Policy_Count__c FROM Account WHERE Id = :acc.Id].Active_Policy_Count__c);
    }

    @IsTest
    static void codeBypassSkipsHandler() {
        TriggerHandler.bypass('PolicyTriggerHandler');
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(3, acc.Id, 'Health', false);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }

        insert policies;

        Assert.isNull([SELECT Active_Policy_Count__c FROM Account WHERE Id = :acc.Id].Active_Policy_Count__c);
    }

    @IsTest
    static void customSettingBypassSkipsHandler() {
        insert new Trigger_Settings__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Bypass_Policy_Trigger__c = true);
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(3, acc.Id, 'Health', false);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }

        insert policies;

        Assert.isNull([SELECT Active_Policy_Count__c FROM Account WHERE Id = :acc.Id].Active_Policy_Count__c);
    }
        @IsTest
    static void undeleteRecalculatesTotals() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(2, acc.Id, 'Health', true);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }
        update policies;

        delete policies[0];
        Assert.areEqual(1, [SELECT Active_Policy_Count__c FROM Account WHERE Id = :acc.Id].Active_Policy_Count__c);

        undelete policies[0];
        Assert.areEqual(2, [SELECT Active_Policy_Count__c FROM Account WHERE Id = :acc.Id].Active_Policy_Count__c);
    }

    @IsTest
    static void bypassAllSettingSkipsHandler() {
        insert new Trigger_Settings__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Bypass_All_Triggers__c = true);
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(3, acc.Id, 'Health', false);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }

        insert policies;

        Assert.isNull([SELECT Active_Policy_Count__c FROM Account WHERE Id = :acc.Id].Active_Policy_Count__c);
    }
}