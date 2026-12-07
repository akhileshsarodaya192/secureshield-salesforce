@IsTest
private class ClaimFraudQueueableTest {

    // Claims are created with the trigger switched off, so each test
    // controls exactly when the job runs.
    private static List<Claim__c> createClaims(Integer count) {
        TriggerHandler.bypass('ClaimTriggerHandler');
        Account acc = TestDataFactory.createAccounts(1, true)[0];
        List<Policy__c> policies = TestDataFactory.createPolicies(count, acc.Id, 'Health', true);
        List<Claim__c> claims = TestDataFactory.createClaims(policies, true);
        TriggerHandler.clearAllBypasses();
        return claims;
    }

    private static List<Id> idsOf(List<Claim__c> claims) {
        return new List<Id>(new Map<Id, Claim__c>(claims).keySet());
    }

    @IsTest
    static void scoresClaimsAndLogsSuccess() {
        List<Claim__c> claims = createClaims(3);
        Test.setMock(HttpCalloutMock.class, new FraudApiMock());

        Test.startTest();
        System.enqueueJob(new ClaimFraudQueueable(idsOf(claims)));
        Test.stopTest();

        Assert.areEqual(3, [SELECT COUNT() FROM Claim__c WHERE Fraud_Score__c = 42.5]);
        List<Integration_Log__c> logs = [
            SELECT Status__c, Related_Record_Id__c, HTTP_Status_Code__c, Correlation_Id__c, Job_Id__c
            FROM Integration_Log__c WHERE Integration_Name__c = 'Claim Fraud Check'
        ];
        Assert.areEqual(3, logs.size());
        for (Integration_Log__c log : logs) {
            Assert.areEqual('Success', log.Status__c);
            Assert.areEqual(200, log.HTTP_Status_Code__c);
            Assert.isNotNull(log.Correlation_Id__c);
            Assert.isNotNull(log.Job_Id__c);
        }
    }

    @IsTest
    static void failedCalloutLeavesScoreEmptyAndSchedulesRetry() {
        List<Claim__c> claims = createClaims(2);
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(503, '{}'));

        Test.startTest();
        System.enqueueJob(new ClaimFraudQueueable(idsOf(claims)));
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Claim__c WHERE Fraud_Score__c != null]);
        List<Integration_Log__c> logs = [
            SELECT Status__c, Retry_Count__c, Next_Retry_At__c
            FROM Integration_Log__c WHERE Integration_Name__c = 'Claim Fraud Check'
        ];
        Assert.areEqual(2, logs.size());
        for (Integration_Log__c log : logs) {
            Assert.areEqual('Retry Pending', log.Status__c);
            Assert.areEqual(1, log.Retry_Count__c);
            Assert.isNotNull(log.Next_Retry_At__c);
        }
    }

    @IsTest
    static void largeBatchesChainIntoFurtherJobs() {
        List<Claim__c> claims = createClaims(3);
        Test.setMock(HttpCalloutMock.class, new FraudApiMock());
        ClaimFraudQueueable.chunkSize = 2;

        Test.startTest();
        // Called directly, so the first chunk (2 claims) runs now and queues a job for the 3rd
        new ClaimFraudQueueable(idsOf(claims)).execute(null);
        Assert.areEqual(1, Limits.getQueueableJobs());
        Test.stopTest();

        Assert.areEqual(3, [SELECT COUNT() FROM Claim__c WHERE Fraud_Score__c = 42.5]);
    }

    @IsTest
    static void emptyListDoesNothing() {
        Test.startTest();
        new ClaimFraudQueueable(new List<Id>()).execute(null);
        new ClaimFraudQueueable(null).execute(null);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void rejectedScoreSaveIsMarkedAsFailedInTheLog() {
        Id claimId = Id.valueOf(Claim__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
        Integration_Log__c rejectedLog = new Integration_Log__c(Status__c = 'Success', Retry_Count__c = 0);
        Integration_Log__c savedLog = new Integration_Log__c(Status__c = 'Success', Retry_Count__c = 0);
        Id otherId = Id.valueOf(Claim__c.SObjectType.getDescribe().getKeyPrefix() + '000000000002');

        // SaveResult cannot be built with new, so it is read from JSON
        Database.SaveResult failed = (Database.SaveResult) JSON.deserialize(
            '{"success":false,"errors":[{"message":"Validation failed","statusCode":"FIELD_CUSTOM_VALIDATION_EXCEPTION","fields":[]}]}',
            Database.SaveResult.class);
        Database.SaveResult worked = (Database.SaveResult) JSON.deserialize(
            '{"success":true,"errors":[]}', Database.SaveResult.class);

        ClaimFraudQueueable.applySaveResults(
            new List<Claim__c>{
                new Claim__c(Id = claimId, Fraud_Score__c = 10),
                new Claim__c(Id = otherId, Fraud_Score__c = 20)
            },
            new List<Database.SaveResult>{ failed, worked },
            new Map<Id, Integration_Log__c>{ claimId => rejectedLog, otherId => savedLog });

        Assert.areEqual('Failed', rejectedLog.Status__c);
        Assert.isTrue(rejectedLog.Error_Message__c.contains('Validation failed'));
        Assert.isNull(rejectedLog.Next_Retry_At__c);
        Assert.areEqual('Success', savedLog.Status__c);
    }

    @IsTest
    static void claimsLeftOverWhenChainingIsBlockedAreLogged() {
        List<Claim__c> claims = createClaims(2);
        Test.setMock(HttpCalloutMock.class, new FraudApiMock());
        ClaimFraudQueueable.chunkSize = 1;
        ClaimFraudQueueable.chainingDisabled = true;

        Test.startTest();
        new ClaimFraudQueueable(idsOf(claims)).execute(null);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Claim__c WHERE Fraud_Score__c = 42.5]);
        List<Integration_Log__c> failed = [
            SELECT Status__c, Error_Message__c FROM Integration_Log__c
            WHERE Status__c = 'Failed' AND Related_Object__c = 'Claim__c'
        ];
        Assert.areEqual(1, failed.size());
        Assert.isTrue(failed[0].Error_Message__c.contains('1 claims not scored'));
    }
}
