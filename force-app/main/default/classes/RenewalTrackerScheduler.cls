public without sharing class RenewalTrackerScheduler implements Schedulable {

    public static final String JOB_NAME = 'SecureShield Nightly Renewal Tracker';
    public static final String CRON_DAILY_3AM = '0 0 3 * * ?';

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new RenewalTrackerBatch(), 200);
    }

    // Safe to call repeatedly: removes the old schedule before creating a new one
    public static Id schedule() {
        for (CronTrigger ct : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME]) {
            System.abortJob(ct.Id);
        }
        return System.schedule(JOB_NAME, CRON_DAILY_3AM, new RenewalTrackerScheduler());
    }
}