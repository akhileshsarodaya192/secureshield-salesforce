public with sharing class AgentCommissionTriggerHandler extends TriggerHandler {

    // Where each status may go next. Clawed Back is final.
    private static final Map<String, Set<String>> NEXT_STATUSES = new Map<String, Set<String>>{
        'Accrued' => new Set<String>{ 'Approved', 'Clawed Back' },
        'Approved' => new Set<String>{ 'Paid', 'Clawed Back' },
        'Paid' => new Set<String>{ 'Clawed Back' },
        'Clawed Back' => new Set<String>()
    };

    private List<Agent_Commission__c> newCommissions;
    private Map<Id, Agent_Commission__c> oldMap;

    public AgentCommissionTriggerHandler() {
        this.newCommissions = (List<Agent_Commission__c>) Trigger.new;
        this.oldMap = (Map<Id, Agent_Commission__c>) Trigger.oldMap;
    }

    protected override Boolean isObjectBypassed(Trigger_Settings__c settings) {
        return settings.Bypass_Commission_Trigger__c;
    }

    protected override void beforeInsert() {
        for (Agent_Commission__c commission : newCommissions) {
            stampDates(commission);
        }
    }

    protected override void beforeUpdate() {
        for (Agent_Commission__c commission : newCommissions) {
            String before = oldMap.get(commission.Id).Status__c;
            if (commission.Status__c == before) {
                continue;
            }
            Set<String> allowed = NEXT_STATUSES.get(before);
            if (allowed != null && !allowed.contains(commission.Status__c)) {
                commission.Status__c.addError(before == 'Accrued' && commission.Status__c == 'Paid'
                    ? 'A commission must be approved before it is paid.'
                    : 'A ' + before + ' commission cannot be changed to ' + commission.Status__c + '.');
                continue;
            }
            if (commission.Status__c == 'Clawed Back' && String.isBlank(commission.Clawback_Reason__c)) {
                commission.Clawback_Reason__c.addError('Enter the reason for the clawback.');
                continue;
            }
            stampDates(commission);
        }
    }

    private void stampDates(Agent_Commission__c commission) {
        if (commission.Status__c == 'Approved' && commission.Approved_Date__c == null) {
            commission.Approved_Date__c = Date.today();
        }
        if (commission.Status__c == 'Paid') {
            if (commission.Approved_Date__c == null) {
                commission.Approved_Date__c = Date.today();
            }
            if (commission.Paid_Date__c == null) {
                commission.Paid_Date__c = Date.today();
            }
        }
    }
}
