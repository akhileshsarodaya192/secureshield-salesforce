public with sharing class QuoteTriggerHandler extends TriggerHandler {

    protected override Boolean isObjectBypassed(Trigger_Settings__c settings) {
        return settings.Bypass_Quote_Trigger__c;
    }

    protected override void afterUpdate() {
        QuoteService.closeOpportunities((List<Quote>) Trigger.new, (Map<Id, Quote>) Trigger.oldMap);
    }
}
