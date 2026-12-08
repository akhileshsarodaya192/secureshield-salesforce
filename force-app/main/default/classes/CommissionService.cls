// without sharing: commission calculation and status updates are system-driven
// regardless of which user recorded the payment or cancelled the policy.
public without sharing class CommissionService {

    public static final String STATUS_ACCRUED = 'Accrued';
    public static final String STATUS_APPROVED = 'Approved';
    public static final String STATUS_CLAWED_BACK = 'Clawed Back';

    @TestVisible
    private static List<Commission_Rule__mdt> ruleOverride;

    public static void createForPaidPayments(List<Premium_Payment__c> paidPayments) {
        if (paidPayments == null || paidPayments.isEmpty() || isBypassed()) {
            return;
        }

        Set<Id> paymentIds = new Set<Id>();
        Set<Id> policyIds = new Set<Id>();
        for (Premium_Payment__c p : paidPayments) {
            if (p.Id != null && p.Policy__c != null && p.Amount__c != null && p.Amount__c > 0) {
                paymentIds.add(p.Id);
                policyIds.add(p.Policy__c);
            }
        }
        if (paymentIds.isEmpty()) {
            return;
        }

        // Skip payments that already have a commission record
        Set<Id> alreadyCommissioned = new Set<Id>();
        for (Agent_Commission__c existing : [
            SELECT Premium_Payment__c
            FROM Agent_Commission__c
            WHERE Premium_Payment__c IN :paymentIds
        ]) {
            alreadyCommissioned.add(existing.Premium_Payment__c);
        }

        Map<Id, Policy__c> policies = new Map<Id, Policy__c>([
            SELECT Id, Agent__c, Policy_Type__c, Renewal_Of__c
            FROM Policy__c
            WHERE Id IN :policyIds
        ]);

        List<Agent_Commission__c> toInsert = new List<Agent_Commission__c>();
        for (Premium_Payment__c payment : paidPayments) {
            if (alreadyCommissioned.contains(payment.Id)) {
                continue;
            }
            Policy__c policy = policies.get(payment.Policy__c);
            if (policy == null || policy.Agent__c == null) {
                continue;
            }

            Boolean isRenewal = policy.Renewal_Of__c != null;
            Commission_Rule__mdt rule = findRule(policy.Policy_Type__c, isRenewal);
            if (rule == null || rule.Rate_Percent__c == null || rule.Rate_Percent__c <= 0) {
                continue;
            }

            Decimal basis = payment.Amount__c;
            Decimal rate = rule.Rate_Percent__c;
            Decimal amount = (basis * rate / 100).setScale(2);
            Boolean needsApproval = rule.Approval_Threshold__c != null && amount > rule.Approval_Threshold__c;
            Date paidOn = payment.Paid_Date__c == null ? Date.today() : payment.Paid_Date__c;

            toInsert.add(new Agent_Commission__c(
                Policy__c = policy.Id,
                Premium_Payment__c = payment.Id,
                Agent__c = policy.Agent__c,
                Commission_Type__c = rule.Commission_Type__c,
                Premium_Basis__c = basis,
                Commission_Rate__c = rate,
                Commission_Amount__c = amount,
                Period_Month__c = paidOn.toStartOfMonth(),
                Status__c = needsApproval ? STATUS_ACCRUED : STATUS_APPROVED,
                Approved_Date__c = needsApproval ? null : Date.today()
            ));
        }

        if (!toInsert.isEmpty()) {
            insert toInsert;
        }
    }

    // Claw back un-clawed commissions when a policy is cancelled
    public static void clawbackForCancelledPolicies(Set<Id> cancelledPolicyIds, String reason) {
        if (cancelledPolicyIds == null || cancelledPolicyIds.isEmpty() || isBypassed()) {
            return;
        }
        List<Agent_Commission__c> commissions = [
            SELECT Id, Status__c, Clawback_Reason__c
            FROM Agent_Commission__c
            WHERE Policy__c IN :cancelledPolicyIds
              AND Status__c != :STATUS_CLAWED_BACK
        ];
        if (commissions.isEmpty()) {
            return;
        }
        String note = String.isBlank(reason) ? 'Policy cancelled' : reason;
        for (Agent_Commission__c c : commissions) {
            c.Status__c = STATUS_CLAWED_BACK;
            c.Clawback_Reason__c = note.left(255);
        }
        update commissions;
    }

    private static Commission_Rule__mdt findRule(String policyType, Boolean isRenewal) {
        List<Commission_Rule__mdt> rules = ruleOverride != null
            ? ruleOverride
            : Commission_Rule__mdt.getAll().values();

        String targetType = isRenewal ? 'Renewal' : 'New Business';

        for (Commission_Rule__mdt rule : rules) {
            if (rule.Is_Active__c && rule.Policy_Type__c == policyType && rule.Commission_Type__c == targetType) {
                return rule;
            }
        }
        return null;
    }

    private static Boolean isBypassed() {
        Trigger_Settings__c settings = Trigger_Settings__c.getInstance();
        return settings != null && (settings.Bypass_All_Triggers__c || settings.Bypass_Commission_Trigger__c);
    }
}