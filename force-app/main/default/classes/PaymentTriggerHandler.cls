// without sharing: activating the policy, building the schedule and moving the next due date are
// system-calculated consequences of a payment, so they must happen whoever recorded it.
public without sharing class PaymentTriggerHandler extends TriggerHandler {

    private static final Set<String> NOT_ACTIVE_YET = new Set<String>{ 'Draft', 'Pending Payment' };

    private List<Premium_Payment__c> newPayments;
    private Map<Id, Premium_Payment__c> oldMap;
    private Map<Id, Premium_Payment__c> newMap;

    public PaymentTriggerHandler() {
        this.newPayments = (List<Premium_Payment__c>) Trigger.new;
        this.oldMap = (Map<Id, Premium_Payment__c>) Trigger.oldMap;
        this.newMap = (Map<Id, Premium_Payment__c>) Trigger.newMap;
    }

    protected override Boolean isObjectBypassed(Trigger_Settings__c settings) {
        return settings.Bypass_Payment_Trigger__c;
    }

    protected override void beforeUpdate() {
        for (Premium_Payment__c payment : newPayments) {
            if (becamePaid(payment) && payment.Paid_Date__c == null) {
                payment.Paid_Date__c = Date.today();
            }
        }
    }

    protected override void afterUpdate() {
        List<Premium_Payment__c> justPaid = new List<Premium_Payment__c>();
        for (Premium_Payment__c payment : newPayments) {
            if (becamePaid(payment)) {
                justPaid.add(payment);
            }
        }
        if (justPaid.isEmpty()) {
            return;
        }

        Map<Id, List<Premium_Payment__c>> paidByPolicy = new Map<Id, List<Premium_Payment__c>>();
        for (Premium_Payment__c payment : justPaid) {
            if (!paidByPolicy.containsKey(payment.Policy__c)) {
                paidByPolicy.put(payment.Policy__c, new List<Premium_Payment__c>());
            }
            paidByPolicy.get(payment.Policy__c).add(payment);
        }

        Map<Id, Policy__c> policies = new Map<Id, Policy__c>([
            SELECT Id, Status__c, Start_Date__c, Payment_Frequency__c, Annual_Premium__c, Next_Due_Date__c
            FROM Policy__c
            WHERE Id IN :paidByPolicy.keySet()
        ]);

        // A Draft policy is activated by its first instalment
        Map<Id, Decimal> firstAmountByPolicy = new Map<Id, Decimal>();
        for (Premium_Payment__c payment : justPaid) {
            Policy__c policy = policies.get(payment.Policy__c);
            if (policy != null && NOT_ACTIVE_YET.contains(policy.Status__c) && payment.Installment_Number__c == 1) {
                firstAmountByPolicy.put(policy.Id, payment.Amount__c);
            }
        }

        // Create the rest of the schedule, once: only when the first instalment is the only row so far
        Set<Id> alreadyScheduled = new Set<Id>();
        if (!firstAmountByPolicy.isEmpty()) {
            for (AggregateResult ar : [
                SELECT Policy__c pol, COUNT(Id) cnt
                FROM Premium_Payment__c
                WHERE Policy__c IN :firstAmountByPolicy.keySet()
                GROUP BY Policy__c
            ]) {
                if ((Integer) ar.get('cnt') > 1) {
                    alreadyScheduled.add((Id) ar.get('pol'));
                }
            }
        }
        List<Premium_Payment__c> scheduleRows = new List<Premium_Payment__c>();
        for (Id policyId : firstAmountByPolicy.keySet()) {
            if (!alreadyScheduled.contains(policyId)) {
                scheduleRows.addAll(PaymentService.buildRemainingInstalments(
                    policies.get(policyId), firstAmountByPolicy.get(policyId)));
            }
        }
        if (!scheduleRows.isEmpty()) {
            List<Database.SaveResult> inserted = Database.insert(scheduleRows, false);
            for (Integer i = 0; i < inserted.size(); i++) {
                if (!inserted[i].isSuccess()) {
                    rejectPolicyPayments(paidByPolicy, scheduleRows[i].Policy__c,
                        'The instalment schedule could not be created: ' + inserted[i].getErrors()[0].getMessage());
                }
            }
        }

        // One update per policy: Active when activated, and the next due date from what is still unpaid
        Map<Id, Date> nextDue = new Map<Id, Date>();
        for (AggregateResult ar : [
            SELECT Policy__c pol, MIN(Due_Date__c) nextDate
            FROM Premium_Payment__c
            WHERE Policy__c IN :policies.keySet() AND Status__c IN :PaymentService.PAYABLE_STATUSES
            GROUP BY Policy__c
        ]) {
            nextDue.put((Id) ar.get('pol'), (Date) ar.get('nextDate'));
        }

        List<Policy__c> toUpdate = new List<Policy__c>();
        for (Policy__c policy : policies.values()) {
            Boolean activating = firstAmountByPolicy.containsKey(policy.Id);
            Date nextDate = nextDue.get(policy.Id);
            if (!activating && nextDate == policy.Next_Due_Date__c) {
                continue;
            }
            Policy__c change = new Policy__c(Id = policy.Id, Next_Due_Date__c = nextDate);
            if (activating) {
                change.Status__c = PolicyService.STATUS_ACTIVE;
            }
            toUpdate.add(change);
        }
        if (!toUpdate.isEmpty()) {
            List<Database.SaveResult> updated = Database.update(toUpdate, false);
            for (Integer i = 0; i < updated.size(); i++) {
                if (!updated[i].isSuccess()) {
                    rejectPolicyPayments(paidByPolicy, toUpdate[i].Id,
                        'The policy could not be updated: ' + updated[i].getErrors()[0].getMessage());
                }
            }
        }

        // Calculate agent commissions for payments that succeeded without policy errors
        List<Premium_Payment__c> validPayments = new List<Premium_Payment__c>();
        for (Premium_Payment__c payment : justPaid) {
            if (!payment.hasErrors()) {
                validPayments.add(payment);
            }
        }
        CommissionService.createForPaidPayments(validPayments);
    }

    private Boolean becamePaid(Premium_Payment__c payment) {
        Premium_Payment__c old = oldMap == null ? null : oldMap.get(payment.Id);
        return payment.Status__c == PaymentService.PAID && (old == null || old.Status__c != PaymentService.PAID);
    }

    // Blocks the payment that triggered the failure, so nothing is half done
    private void rejectPolicyPayments(Map<Id, List<Premium_Payment__c>> paidByPolicy, Id policyId, String message) {
        for (Premium_Payment__c payment : paidByPolicy.get(policyId)) {
            newMap.get(payment.Id).addError(message);
        }
    }
}