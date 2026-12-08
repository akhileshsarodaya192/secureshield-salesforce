public with sharing class PolicyTriggerHandler extends TriggerHandler {

    private List<Policy__c> newPolicies;
    private Map<Id, Policy__c> oldMap;

    public PolicyTriggerHandler() {
        this.newPolicies = (List<Policy__c>) Trigger.new;
        this.oldMap = (Map<Id, Policy__c>) Trigger.oldMap;
    }

    protected override Boolean isObjectBypassed(Trigger_Settings__c settings) {
        return settings.Bypass_Policy_Trigger__c;
    }

    protected override void beforeInsert() {
        for (Policy__c p : newPolicies) {
            if (String.isBlank(p.Status__c)) {
                p.Status__c = PolicyService.STATUS_DRAFT;
            }
        }
        PolicyService.validateDates(newPolicies);
    }

    protected override void beforeUpdate() {
        PolicyService.validateDates(newPolicies);
        PolicyService.blockReactivation(newPolicies, oldMap);
    }

    protected override void afterInsert() {
        PolicyService.recalculateAccountTotals(
            PolicyService.collectAccountIds(newPolicies, null));
    }

    protected override void afterUpdate() {
        PolicyService.recalculateAccountTotals(
            PolicyService.collectAccountIds(newPolicies, oldMap));

        Set<Id> newlyCancelled = new Set<Id>();
        for (Policy__c p : newPolicies) {
            Policy__c old = oldMap.get(p.Id);
            if (p.Status__c == PolicyService.STATUS_CANCELLED && old.Status__c != PolicyService.STATUS_CANCELLED) {
                newlyCancelled.add(p.Id);
            }
        }
        if (!newlyCancelled.isEmpty()) {
            CommissionService.clawbackForCancelledPolicies(newlyCancelled, 'Policy cancelled');
        }
    }

    protected override void afterDelete() {
        PolicyService.recalculateAccountTotals(
            PolicyService.collectAccountIds((List<Policy__c>) Trigger.old, null));
    }

    protected override void afterUndelete() {
        PolicyService.recalculateAccountTotals(
            PolicyService.collectAccountIds(newPolicies, null));
    }
}