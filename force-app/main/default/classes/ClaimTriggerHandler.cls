public with sharing class ClaimTriggerHandler extends TriggerHandler {

    private List<Claim__c> newClaims;

    public ClaimTriggerHandler() {
        this.newClaims = (List<Claim__c>) Trigger.new;
    }

    protected override Boolean isObjectBypassed(Trigger_Settings__c settings) {
        return settings.Bypass_Claim_Trigger__c;
    }

    // One job for the whole batch of new claims, however many arrive together
    protected override void afterInsert() {
        List<Id> claimIds = new List<Id>();
        for (Claim__c claim : newClaims) {
            claimIds.add(claim.Id);
        }
        if (!claimIds.isEmpty()) {
            System.enqueueJob(new ClaimFraudQueueable(claimIds));
        }
    }
}
