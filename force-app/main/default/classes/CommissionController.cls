public with sharing class CommissionController {

    private static final String CLAWED_BACK = 'Clawed Back';
    private static final Set<String> SETTABLE_STATUSES = new Set<String>{ 'Approved', 'Paid' };

    public class MonthTotal {
        @AuraEnabled public Date monthStart;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Integer count;
    }

    public class Row {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String policyNumber;
        @AuraEnabled public Integer installmentNumber;
        @AuraEnabled public String commissionType;
        @AuraEnabled public Decimal premiumBasis;
        @AuraEnabled public Decimal ratePercent;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public String status;
        @AuraEnabled public Date periodMonth;
    }

    public class Summary {
        @AuraEnabled public Decimal accruedTotal = 0;
        @AuraEnabled public Decimal approvedTotal = 0;
        @AuraEnabled public Decimal paidTotal = 0;
        @AuraEnabled public Decimal clawedBackTotal = 0;
        @AuraEnabled public List<MonthTotal> months = new List<MonthTotal>();
        @AuraEnabled public List<Row> rows = new List<Row>();
        @AuraEnabled public String scope;
    }

    // On a Policy page it shows that policy's commission. Anywhere else it shows the signed-in agent's.
    @AuraEnabled(cacheable=true)
    public static Summary getSummary(Id policyId) {
        Id agentId = UserInfo.getUserId();
        Summary summary = new Summary();
        summary.scope = policyId == null ? 'My commission' : 'Commission on this policy';

        List<AggregateResult> byStatus = policyId != null
            ? [SELECT Status__c st, SUM(Commission_Amount__c) total FROM Agent_Commission__c
               WHERE Policy__c = :policyId GROUP BY Status__c]
            : [SELECT Status__c st, SUM(Commission_Amount__c) total FROM Agent_Commission__c
               WHERE Agent__c = :agentId GROUP BY Status__c];
        for (AggregateResult ar : byStatus) {
            Decimal total = (Decimal) ar.get('total');
            String status = (String) ar.get('st');
            if (status == 'Accrued') {
                summary.accruedTotal = total;
            } else if (status == 'Approved') {
                summary.approvedTotal = total;
            } else if (status == 'Paid') {
                summary.paidTotal = total;
            } else if (status == 'Clawed Back') {
                summary.clawedBackTotal = total;
            }
        }

        List<AggregateResult> byMonth = policyId != null
            ? [SELECT Period_Month__c m, SUM(Commission_Amount__c) total, COUNT(Id) cnt FROM Agent_Commission__c
               WHERE Policy__c = :policyId AND Status__c != :CLAWED_BACK
               GROUP BY Period_Month__c ORDER BY Period_Month__c DESC LIMIT 12]
            : [SELECT Period_Month__c m, SUM(Commission_Amount__c) total, COUNT(Id) cnt FROM Agent_Commission__c
               WHERE Agent__c = :agentId AND Status__c != :CLAWED_BACK
               GROUP BY Period_Month__c ORDER BY Period_Month__c DESC LIMIT 12];
        for (AggregateResult ar : byMonth) {
            MonthTotal month = new MonthTotal();
            month.monthStart = (Date) ar.get('m');
            month.amount = (Decimal) ar.get('total');
            month.count = (Integer) ar.get('cnt');
            summary.months.add(month);
        }

        List<Agent_Commission__c> commissions = policyId != null
            ? [SELECT Id, Name, Policy__r.Policy_Number__c, Premium_Payment__r.Installment_Number__c, Commission_Type__c,
                      Premium_Basis__c, Commission_Rate__c, Commission_Amount__c, Status__c, Period_Month__c
               FROM Agent_Commission__c WHERE Policy__c = :policyId
               ORDER BY CreatedDate DESC, Name DESC LIMIT 200]
            : [SELECT Id, Name, Policy__r.Policy_Number__c, Premium_Payment__r.Installment_Number__c, Commission_Type__c,
                      Premium_Basis__c, Commission_Rate__c, Commission_Amount__c, Status__c, Period_Month__c
               FROM Agent_Commission__c WHERE Agent__c = :agentId
               ORDER BY CreatedDate DESC, Name DESC LIMIT 200];
        for (Agent_Commission__c commission : commissions) {
            Row row = new Row();
            row.id = commission.Id;
            row.name = commission.Name;
            row.policyNumber = commission.Policy__r.Policy_Number__c;
            row.installmentNumber = commission.Premium_Payment__r.Installment_Number__c == null
                ? null : commission.Premium_Payment__r.Installment_Number__c.intValue();
            row.commissionType = commission.Commission_Type__c;
            row.premiumBasis = commission.Premium_Basis__c;
            row.ratePercent = commission.Commission_Rate__c;
            row.amount = commission.Commission_Amount__c;
            row.status = commission.Status__c;
            row.periodMonth = commission.Period_Month__c;
            summary.rows.add(row);
        }
        return summary;
    }

    // Approve, then pay. Clawback happens only when the premium is refunded.
    @AuraEnabled
    public static void changeStatus(Id commissionId, String newStatus) {
        if (commissionId == null || !SETTABLE_STATUSES.contains(newStatus)) {
            throw fail('Status ' + newStatus + ' cannot be set here.');
        }
        try {
            update new Agent_Commission__c(Id = commissionId, Status__c = newStatus);
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException aura = new AuraHandledException(message);
        aura.setMessage(message);
        return aura;
    }
}
