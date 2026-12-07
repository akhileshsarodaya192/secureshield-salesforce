// Calls the external fraud-scoring API for one claim and turns the answer into
// a plain result object. It does no DML, so the caller can run many callouts
// first and save everything afterwards (Salesforce blocks callouts after DML).
public without sharing class ClaimFraudService {

    public class FraudResult {
        public Id claimId;
        public Boolean success = false;
        public Boolean retryable = false;
        public Decimal score;
        public Integer statusCode;
        public String requestSummary;
        public String responseBody;
        public String errorMessage;
        public String correlationId;
        public Long durationMs;
    }

    public static final String NAMED_CREDENTIAL = 'callout:Fraud_Check_API';
    public static final String INTEGRATION_NAME = 'Claim Fraud Check';
    public static final Integer RETRY_DELAY_MINUTES = 15;

    // The demo endpoint (httpbin.org/response-headers) simply echoes the query
    // parameters back as JSON. This stand-in rule produces the score we send;
    // a real fraud API would compute it from its own model.
    public static Decimal riskSignal(Claim__c claim) {
        Decimal amount = claim.Claimed_Amount__c == null ? 0 : claim.Claimed_Amount__c;
        return Math.min(99, amount / 10000).setScale(1, RoundingMode.HALF_UP);
    }

    public static FraudResult checkClaim(Claim__c claim) {
        FraudResult result = new FraudResult();
        result.claimId = claim.Id;
        result.correlationId = newCorrelationId();

        String claimIdText = claim.Id == null ? '' : String.valueOf(claim.Id);
        String path = '/response-headers?claimId=' + EncodingUtil.urlEncode(claimIdText, 'UTF-8')
            + '&fraudScore=' + riskSignal(claim);
        result.requestSummary = 'GET ' + path;

        HttpRequest request = new HttpRequest();
        request.setEndpoint(NAMED_CREDENTIAL + path);
        request.setMethod('GET');
        request.setTimeout(20000);
        request.setHeader('X-Correlation-Id', result.correlationId);

        Long startedAt = System.currentTimeMillis();
        try {
            HttpResponse response = new Http().send(request);
            result.statusCode = response.getStatusCode();
            result.responseBody = response.getBody();
            if (result.statusCode >= 200 && result.statusCode < 300) {
                result.score = parseScore(result.responseBody);
                result.success = true;
            } else {
                result.errorMessage = 'HTTP ' + result.statusCode + ' ' + response.getStatus();
            }
        } catch (Exception e) {
            result.errorMessage = e.getTypeName() + ': ' + e.getMessage();
        }
        result.durationMs = System.currentTimeMillis() - startedAt;

        // Timeouts, 429 and 5xx are worth trying again later. A bad request or a
        // response we cannot read will not fix itself.
        result.retryable = !result.success
            && (result.statusCode == null || result.statusCode >= 500 || result.statusCode == 429);
        return result;
    }

    public static Decimal parseScore(String body) {
        Map<String, Object> json = (Map<String, Object>) JSON.deserializeUntyped(body);
        Object raw = json.get('fraudScore');
        if (raw == null) {
            throw new FraudServiceException('Response has no fraudScore.');
        }
        Decimal score = Decimal.valueOf(String.valueOf(raw));
        if (score < 0 || score > 100) {
            throw new FraudServiceException('fraudScore ' + score + ' is outside 0-100.');
        }
        return score;
    }

    public static Integration_Log__c buildLog(FraudResult result, String jobId) {
        String status = result.success
            ? IntegrationLogger.STATUS_SUCCESS
            : (result.retryable ? IntegrationLogger.STATUS_RETRY : IntegrationLogger.STATUS_FAILED);

        return new Integration_Log__c(
            Source_System__c = IntegrationLogger.SOURCE_FRAUD,
            Integration_Name__c = INTEGRATION_NAME,
            Direction__c = IntegrationLogger.DIRECTION_OUTBOUND,
            Status__c = status,
            HTTP_Status_Code__c = result.statusCode,
            Request_Body__c = IntegrationLogger.truncate(
                result.requestSummary, Integration_Log__c.Request_Body__c.getDescribe()),
            Response_Body__c = IntegrationLogger.truncate(
                result.responseBody, Integration_Log__c.Response_Body__c.getDescribe()),
            Error_Message__c = IntegrationLogger.truncate(
                result.errorMessage, Integration_Log__c.Error_Message__c.getDescribe()),
            Related_Object__c = 'Claim__c',
            Related_Record_Id__c = result.claimId == null ? null : String.valueOf(result.claimId),
            Correlation_Id__c = result.correlationId,
            Job_Id__c = jobId,
            Retry_Count__c = result.retryable ? 1 : 0,
            Next_Retry_At__c = result.retryable ? System.now().addMinutes(RETRY_DELAY_MINUTES) : null,
            Duration_ms__c = result.durationMs
        );
    }

    private static String newCorrelationId() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(128)).substring(0, 16);
    }

    public class FraudServiceException extends Exception {}
}
