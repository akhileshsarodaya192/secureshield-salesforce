// without sharing: this is a system process that must see every policy,
// whichever user the job runs as (Policy is Private in the sharing model).
public without sharing class PolicyLapseBatch implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer GRACE_DAYS = 30;
    public static final Decimal LATE_FEE_RATE = 0.02;

    // Stateful: these totals survive across the batch's execute() calls
    @TestVisible private Integer processed = 0;
    @TestVisible private Integer failed = 0;
    private List<String> errors = new List<String>();

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Date today = Date.today();
        return Database.getQueryLocator([
            SELECT Id, Policy__c, Amount__c, Due_Date__c, Status__c, Late_Fee__c
            FROM Premium_Payment__c
            WHERE Status__c IN ('Due', 'Overdue')
              AND Due_Date__c < :today
              AND Policy__r.Status__c = 'Active'
            ORDER BY Policy__c
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Premium_Payment__c> scope) {
        Date today = Date.today();
        List<Premium_Payment__c> paymentsToUpdate = new List<Premium_Payment__c>();
        Map<Id, Policy__c> policiesToLapse = new Map<Id, Policy__c>();

        for (Premium_Payment__c pay : scope) {
            processed++;
            if (pay.Status__c == 'Due') {
                Decimal amount = (pay.Amount__c == null) ? 0 : pay.Amount__c;
                // Fresh record with only the fields we change; never resend Policy__c
                paymentsToUpdate.add(new Premium_Payment__c(
                    Id = pay.Id,
                    Status__c = 'Overdue',
                    Late_Fee__c = (amount * LATE_FEE_RATE).setScale(2)
                ));
            }
            if (pay.Due_Date__c.daysBetween(today) > GRACE_DAYS) {
                policiesToLapse.put(pay.Policy__c, new Policy__c(Id = pay.Policy__c, Status__c = 'Lapsed'));
            }
        }

        // allOrNone = false: one bad record must not roll back the whole scope
        List<Policy__c> policyList = policiesToLapse.values();
        handleResults(Database.update(paymentsToUpdate, false), paymentsToUpdate);
        handleResults(Database.update(policyList, false), policyList);
    }

    public void finish(Database.BatchableContext bc) {
        insert new Integration_Log__c(
            Source_System__c = 'Batch Job',
            Integration_Name__c = 'PolicyLapseBatch',
            Direction__c = 'Internal',
            Status__c = (failed == 0) ? 'Success' : 'Partial',
            Job_Id__c = bc.getJobId(),
            Records_Processed__c = processed,
            Records_Failed__c = failed,
            Related_Object__c = 'Premium_Payment__c',
            Error_Message__c = errors.isEmpty() ? null : String.join(errors, '\n').left(10000)
        );
    }

    private void handleResults(List<Database.SaveResult> results, List<SObject> records) {
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                continue;
            }
            failed++;
            if (errors.size() < 50) {
                errors.add(records[i].Id + ': ' + results[i].getErrors()[0].getMessage());
            }
        }
    }
}