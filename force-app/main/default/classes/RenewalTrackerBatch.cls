public without sharing class RenewalTrackerBatch implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer LOOKAHEAD_DAYS = 30;

    @TestVisible
    private Date asOfDate;
    private Integer processedCount = 0;
    private Integer upsertedCount = 0;
    private Integer errorCount = 0;
    private Datetime startedAt;

    public RenewalTrackerBatch() {
        this(Date.today());
    }

    public RenewalTrackerBatch(Date asOfDate) {
        this.asOfDate = asOfDate == null ? Date.today() : asOfDate;
        this.startedAt = Datetime.now();
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Date horizon = asOfDate.addDays(LOOKAHEAD_DAYS);
        return Database.getQueryLocator([
            SELECT Id, End_Date__c, Annual_Premium__c, Claims_Count__c, Payment_Frequency__c
            FROM Policy__c
            WHERE Status__c = :PolicyService.STATUS_ACTIVE
              AND End_Date__c >= :asOfDate
              AND End_Date__c <= :horizon
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Policy__c> scope) {
        Set<String> keys = new Set<String>();
        for (Policy__c p : scope) {
            keys.add(RenewalService.trackerKey(p.Id, p.End_Date__c.addDays(1)));
        }

        Map<String, Renewal_Tracker__c> existingByKey = new Map<String, Renewal_Tracker__c>();
        for (Renewal_Tracker__c t : [
            SELECT Id, Tracker_Key__c, Status__c, Reminder_30_Day_Sent__c, Reminder_15_Day_Sent__c, Reminder_7_Day_Sent__c
            FROM Renewal_Tracker__c
            WHERE Tracker_Key__c IN :keys
        ]) {
            existingByKey.put(t.Tracker_Key__c, t);
        }

        List<Renewal_Tracker__c> toUpsert = new List<Renewal_Tracker__c>();
        for (Policy__c p : scope) {
            processedCount++;
            String key = RenewalService.trackerKey(p.Id, p.End_Date__c.addDays(1));
            Renewal_Tracker__c existing = existingByKey.get(key);
            if (existing != null && (existing.Status__c == RenewalService.TRACKER_RENEWED
                    || existing.Status__c == RenewalService.TRACKER_LAPSED
                    || existing.Status__c == 'Declined')) {
                continue;
            }
            toUpsert.add(RenewalService.buildTracker(p, existing, asOfDate));
        }

        if (!toUpsert.isEmpty()) {
            List<Database.UpsertResult> results = Database.upsert(toUpsert, Renewal_Tracker__c.Tracker_Key__c, false);
            for (Database.UpsertResult sr : results) {
                if (sr.isSuccess()) {
                    upsertedCount++;
                } else {
                    errorCount++;
                }
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
        Long elapsed = startedAt == null ? 0 : (Datetime.now().getTime() - startedAt.getTime());
        String summary = 'RenewalTrackerBatch processed ' + processedCount + ' policies, upserted '
            + upsertedCount + ' trackers, errors: ' + errorCount;
        IntegrationLogger.write(new List<Integration_Log__c>{
            new Integration_Log__c(
                Direction__c = IntegrationLogger.DIRECTION_OUTBOUND,
                Status__c = errorCount > 0 ? IntegrationLogger.STATUS_FAILED : IntegrationLogger.STATUS_SUCCESS,
                Response_Body__c = summary,
                Duration_Ms__c = elapsed
            )
        });
    }
}