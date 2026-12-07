// Scores claims in chunks. Each job handles one chunk, then chains a new job
// for whatever is left, so no single job gets near the callout limit (100).
public without sharing class ClaimFraudQueueable implements Queueable, Database.AllowsCallouts {

    @TestVisible
    private static Integer chunkSize = 10;

    // Lets a test pretend that chaining is not possible
    @TestVisible
    private static Boolean chainingDisabled = false;

    private List<Id> pendingIds;

    public ClaimFraudQueueable(List<Id> claimIds) {
        this.pendingIds = claimIds;
    }

    public void execute(QueueableContext context) {
        if (pendingIds == null || pendingIds.isEmpty()) {
            return;
        }
        String jobId = context == null ? null : String.valueOf(context.getJobId());

        List<Id> current = new List<Id>();
        List<Id> remaining = new List<Id>();
        for (Integer i = 0; i < pendingIds.size(); i++) {
            if (i < chunkSize) {
                current.add(pendingIds[i]);
            } else {
                remaining.add(pendingIds[i]);
            }
        }

        List<Claim__c> claims = [
            SELECT Id, Claimed_Amount__c, Claim_Type__c
            FROM Claim__c
            WHERE Id IN :current
        ];

        // Step 1: all callouts, no DML
        List<Claim__c> updates = new List<Claim__c>();
        Map<Id, Integration_Log__c> logByClaim = new Map<Id, Integration_Log__c>();
        for (Claim__c claim : claims) {
            ClaimFraudService.FraudResult result = ClaimFraudService.checkClaim(claim);
            logByClaim.put(claim.Id, ClaimFraudService.buildLog(result, jobId));
            if (result.success) {
                // Fresh record with only the changed field, same pattern as the lapse batch
                updates.add(new Claim__c(Id = claim.Id, Fraud_Score__c = result.score));
            }
        }

        // Step 2: save scores, and mark the log if a save was rejected
        if (!updates.isEmpty()) {
            applySaveResults(updates, Database.update(updates, false), logByClaim);
        }
        IntegrationLogger.write(logByClaim.values());

        chainRemaining(remaining, jobId);
    }

    @TestVisible
    private static void applySaveResults(List<Claim__c> updates, List<Database.SaveResult> saved,
                                         Map<Id, Integration_Log__c> logByClaim) {
        for (Integer i = 0; i < saved.size(); i++) {
            if (!saved[i].isSuccess()) {
                markSaveFailure(logByClaim.get(updates[i].Id), saved[i].getErrors()[0].getMessage());
            }
        }
    }

    private static void markSaveFailure(Integration_Log__c log, String message) {
        log.Status__c = IntegrationLogger.STATUS_FAILED;
        log.Retry_Count__c = 0;
        log.Next_Retry_At__c = null;
        log.Error_Message__c = IntegrationLogger.truncate(
            'Score received but claim update failed: ' + message,
            Integration_Log__c.Error_Message__c.getDescribe());
    }

    private static void chainRemaining(List<Id> remaining, String jobId) {
        if (remaining.isEmpty()) {
            return;
        }
        String problem;
        if (!canChain()) {
            problem = 'Queueable stack depth limit reached';
        } else {
            try {
                System.enqueueJob(new ClaimFraudQueueable(remaining));
                return;
            } catch (AsyncException e) {
                problem = e.getMessage();
            }
        }
        // Do not lose the claims silently: leave a log so they can be re-queued
        IntegrationLogger.write(new List<Integration_Log__c>{
            new Integration_Log__c(
                Source_System__c = IntegrationLogger.SOURCE_FRAUD,
                Integration_Name__c = ClaimFraudService.INTEGRATION_NAME,
                Direction__c = IntegrationLogger.DIRECTION_OUTBOUND,
                Status__c = IntegrationLogger.STATUS_FAILED,
                Error_Message__c = remaining.size() + ' claims not scored. ' + problem,
                Related_Object__c = 'Claim__c',
                Job_Id__c = jobId
            )
        });
    }

    private static Boolean canChain() {
        if (chainingDisabled) {
            return false;
        }
        // AsyncInfo only works inside a running Queueable; outside one, chaining is fine
        if (!System.isQueueable()) {
            return true;
        }
        return !System.AsyncInfo.hasMaxStackDepth()
            || System.AsyncInfo.getCurrentQueueableStackDepth()
                < System.AsyncInfo.getMaximumQueueableStackDepth();
    }
}
