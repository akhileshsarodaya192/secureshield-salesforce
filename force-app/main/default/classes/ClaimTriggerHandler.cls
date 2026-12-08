public with sharing class ClaimTriggerHandler extends TriggerHandler {

    private List<Claim__c> newClaims;
    private Map<Id, Claim__c> oldMap;

    public ClaimTriggerHandler() {
        this.newClaims = (List<Claim__c>) Trigger.new;
        this.oldMap = (Map<Id, Claim__c>) Trigger.oldMap;
    }

    protected override Boolean isObjectBypassed(Trigger_Settings__c settings) {
        return settings.Bypass_Claim_Trigger__c;
    }

    protected override void beforeInsert() {
        ClaimService.validateNewClaims(newClaims);
    }

    // One fraud job for the whole batch of new claims, plus Policy claim rollup
    protected override void afterInsert() {
        List<Id> claimIds = new List<Id>();
        for (Claim__c claim : newClaims) {
            claimIds.add(claim.Id);
        }
        if (!claimIds.isEmpty()) {
            System.enqueueJob(new ClaimFraudQueueable(claimIds));
        }
        ClaimService.recalculatePolicyClaimTotals(
            ClaimService.collectPolicyIds(newClaims, null));
    }

    protected override void afterUpdate() {
        ClaimService.recalculatePolicyClaimTotals(
            ClaimService.collectPolicyIds(newClaims, oldMap));
    }

    protected override void afterDelete() {
        ClaimService.recalculatePolicyClaimTotals(
            ClaimService.collectPolicyIds((List<Claim__c>) Trigger.old, null));
    }

    protected override void afterUndelete() {
        ClaimService.recalculatePolicyClaimTotals(
            ClaimService.collectPolicyIds(newClaims, null));
    }
}