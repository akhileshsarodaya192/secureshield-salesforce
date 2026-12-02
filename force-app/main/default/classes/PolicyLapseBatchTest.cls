@IsTest
private class PolicyLapseBatchTest {

    private static List<Policy__c> createActivePolicies(Integer count) {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(count, acc.Id, 'Health', false);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }
        insert policies;
        return policies;
    }

    @IsTest
    static void lapsesPoliciesMoreThan30DaysOverdue() {
        List<Policy__c> policies = createActivePolicies(200);
        TestDataFactory.createPayments(policies, Date.today().addDays(-45), 'Due', true);

        Test.startTest();
        Database.executeBatch(new PolicyLapseBatch(), 200);
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Premium_Payment__c WHERE Status__c = 'Overdue']);
        Assert.areEqual(200, [SELECT COUNT() FROM Policy__c WHERE Status__c = 'Lapsed']);
        Assert.areEqual(60.00, [SELECT Late_Fee__c FROM Premium_Payment__c LIMIT 1].Late_Fee__c); // 2% of 3000

        // The policy trigger recalculated the Account totals
        Assert.areEqual(0, [SELECT Active_Policy_Count__c FROM Account LIMIT 1].Active_Policy_Count__c);

        Integration_Log__c log = [
            SELECT Status__c, Records_Processed__c, Records_Failed__c
            FROM Integration_Log__c WHERE Integration_Name__c = 'PolicyLapseBatch'
        ];
        Assert.areEqual('Success', log.Status__c);
        Assert.areEqual(200, log.Records_Processed__c);
        Assert.areEqual(0, log.Records_Failed__c);
    }

    @IsTest
    static void withinGracePeriodOnlyMarksOverdue() {
        List<Policy__c> policies = createActivePolicies(5);
        TestDataFactory.createPayments(policies, Date.today().addDays(-10), 'Due', true);

        Test.startTest();
        Database.executeBatch(new PolicyLapseBatch(), 200);
        Test.stopTest();

        Assert.areEqual(5, [SELECT COUNT() FROM Premium_Payment__c WHERE Status__c = 'Overdue']);
        Assert.areEqual(5, [SELECT COUNT() FROM Policy__c WHERE Status__c = 'Active']);
    }

    @IsTest
    static void ignoresPaidPayments() {
        List<Policy__c> policies = createActivePolicies(5);
        TestDataFactory.createPayments(policies, Date.today().addDays(-60), 'Paid', true);

        Test.startTest();
        Database.executeBatch(new PolicyLapseBatch(), 200);
        Test.stopTest();

        Assert.areEqual(5, [SELECT COUNT() FROM Policy__c WHERE Status__c = 'Active']);
        Assert.areEqual(0, [SELECT COUNT() FROM Premium_Payment__c WHERE Status__c = 'Overdue']);
    }

    @IsTest
    static void logsPartialFailureWithoutStoppingTheBatch() {
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(2, acc.Id, 'Health', false);
        for (Policy__c p : policies) {
            p.Status__c = 'Active';
        }
        // Policy 1 has bad dates, saved with the trigger bypassed. Lapsing it
        // later fails the trigger's date validation, which gives us a real failure.
        policies[0].End_Date__c = policies[0].Start_Date__c.addDays(-1);
        TriggerHandler.bypass('PolicyTriggerHandler');
        insert policies;
        TriggerHandler.clearBypass('PolicyTriggerHandler');

        TestDataFactory.createPayments(policies, Date.today().addDays(-45), 'Due', true);

        Test.startTest();
        Database.executeBatch(new PolicyLapseBatch(), 200);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Policy__c WHERE Status__c = 'Lapsed']);

        Integration_Log__c log = [
            SELECT Status__c, Records_Failed__c, Error_Message__c
            FROM Integration_Log__c WHERE Integration_Name__c = 'PolicyLapseBatch'
        ];
        Assert.areEqual('Partial', log.Status__c);
        Assert.areEqual(1, log.Records_Failed__c);
        Assert.isTrue(log.Error_Message__c.contains('End date must be after'));
    }

    @IsTest
    static void schedulerCreatesNightlyJob() {
        Test.startTest();
        Id jobId = PolicyLapseScheduler.schedule();
        Test.stopTest();

        CronTrigger ct = [SELECT CronExpression, TimesTriggered FROM CronTrigger WHERE Id = :jobId];
        Assert.areEqual(PolicyLapseScheduler.CRON_2AM_DAILY, ct.CronExpression);
        Assert.areEqual(0, ct.TimesTriggered);
    }
    
    /*@IsTest
    static void diagnose() {
        List<Policy__c> policies = createActivePolicies(1);
        TestDataFactory.createPayments(policies, Date.today().addDays(-10), 'Due', true);
        Test.startTest();
        Database.executeBatch(new PolicyLapseBatch(), 200);
        Test.stopTest();
        Integration_Log__c log = [SELECT Status__c, Error_Message__c FROM Integration_Log__c LIMIT 1];
        Assert.areEqual('Success', log.Status__c, 'BATCH ERROR: ' + log.Error_Message__c);
    }*/

    @IsTest
    static void schedulingTwiceReplacesTheOldJob() {
        Test.startTest();
        PolicyLapseScheduler.schedule();
        PolicyLapseScheduler.schedule();
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger
            WHERE CronJobDetail.Name = :PolicyLapseScheduler.JOB_NAME]);
    }
}