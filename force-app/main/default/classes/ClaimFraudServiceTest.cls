@IsTest
private class ClaimFraudServiceTest {

    private static Claim__c sampleClaim() {
        return new Claim__c(Claimed_Amount__c = 50000, Claim_Type__c = 'Reimbursement');
    }

    @IsTest
    static void successReturnsScoreAndBuildsRequest() {
        FraudApiMock mock = new FraudApiMock();
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        ClaimFraudService.FraudResult r = ClaimFraudService.checkClaim(sampleClaim());
        Test.stopTest();

        Assert.isTrue(r.success);
        Assert.isFalse(r.retryable);
        Assert.areEqual(42.5, r.score);
        Assert.areEqual(200, r.statusCode);
        Assert.isTrue(mock.lastRequest.getEndpoint().startsWith('callout:Fraud_Check_API/response-headers'));
        Assert.isTrue(mock.lastRequest.getEndpoint().contains('fraudScore=5.0'));
        Assert.areEqual('GET', mock.lastRequest.getMethod());
        Assert.isNotNull(mock.lastRequest.getHeader('X-Correlation-Id'));
    }

    @IsTest
    static void serverErrorIsRetryable() {
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(503, '{}'));

        ClaimFraudService.FraudResult r = ClaimFraudService.checkClaim(sampleClaim());

        Assert.isFalse(r.success);
        Assert.isTrue(r.retryable);
        Assert.areEqual(503, r.statusCode);
        Assert.isTrue(r.errorMessage.contains('HTTP 503'));
    }

    @IsTest
    static void tooManyRequestsIsRetryable() {
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(429, '{}'));
        Assert.isTrue(ClaimFraudService.checkClaim(sampleClaim()).retryable);
    }

    @IsTest
    static void clientErrorIsNotRetryable() {
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(400, '{}'));

        ClaimFraudService.FraudResult r = ClaimFraudService.checkClaim(sampleClaim());

        Assert.isFalse(r.success);
        Assert.isFalse(r.retryable);
    }

    @IsTest
    static void timeoutIsRetryable() {
        FraudApiMock mock = new FraudApiMock();
        mock.throwTimeout = true;
        Test.setMock(HttpCalloutMock.class, mock);

        ClaimFraudService.FraudResult r = ClaimFraudService.checkClaim(sampleClaim());

        Assert.isFalse(r.success);
        Assert.isTrue(r.retryable);
        Assert.isNull(r.statusCode);
        Assert.isTrue(r.errorMessage.contains('Read timed out'));
    }

    @IsTest
    static void missingScoreIsAFailureNotARetry() {
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(200, '{"other": "x"}'));

        ClaimFraudService.FraudResult r = ClaimFraudService.checkClaim(sampleClaim());

        Assert.isFalse(r.success);
        Assert.isFalse(r.retryable);
        Assert.isTrue(r.errorMessage.contains('no fraudScore'));
    }

    @IsTest
    static void scoreOutsideRangeIsRejected() {
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(200, '{"fraudScore": "150"}'));

        ClaimFraudService.FraudResult r = ClaimFraudService.checkClaim(sampleClaim());

        Assert.isFalse(r.success);
        Assert.isTrue(r.errorMessage.contains('outside 0-100'));
    }

    @IsTest
    static void unreadableBodyIsAFailure() {
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(200, 'not json'));
        Assert.isFalse(ClaimFraudService.checkClaim(sampleClaim()).success);
    }

    @IsTest
    static void riskSignalScalesWithAmountAndCapsAt99() {
        Assert.areEqual(0, ClaimFraudService.riskSignal(new Claim__c()));
        Assert.areEqual(5.0, ClaimFraudService.riskSignal(new Claim__c(Claimed_Amount__c = 50000)));
        Assert.areEqual(99, ClaimFraudService.riskSignal(new Claim__c(Claimed_Amount__c = 5000000)));
    }

    @IsTest
    static void logCarriesTheOutcome() {
        Test.setMock(HttpCalloutMock.class, new FraudApiMock(503, '{}'));
        ClaimFraudService.FraudResult r = ClaimFraudService.checkClaim(sampleClaim());

        Integration_Log__c log = ClaimFraudService.buildLog(r, 'JOB1');

        Assert.areEqual('Retry Pending', log.Status__c);
        Assert.areEqual('Outbound', log.Direction__c);
        Assert.areEqual('Fraud Service', log.Source_System__c);
        Assert.areEqual(1, log.Retry_Count__c);
        Assert.isNotNull(log.Next_Retry_At__c);
        Assert.areEqual('JOB1', log.Job_Id__c);
    }

    @IsTest
    static void longTextIsCutToFieldLength() {
        Integer max = Integration_Log__c.Response_Body__c.getDescribe().getLength();
        String longText = 'x'.repeat(max + 500);

        Assert.areEqual(max, IntegrationLogger.truncate(longText, Integration_Log__c.Response_Body__c.getDescribe()).length());
        Assert.isNull(IntegrationLogger.truncate(null, Integration_Log__c.Response_Body__c.getDescribe()));
        Assert.areEqual('short', IntegrationLogger.truncate('short', Integration_Log__c.Response_Body__c.getDescribe()));
    }

    @IsTest
    static void writingNothingDoesNothing() {
        IntegrationLogger.write(null);
        IntegrationLogger.write(new List<Integration_Log__c>());
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }
}
