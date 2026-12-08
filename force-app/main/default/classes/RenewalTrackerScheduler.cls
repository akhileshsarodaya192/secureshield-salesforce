public without sharing class RenewalTrackerScheduler implements Schedulable {

    public static final String JOB_NAME = 'SecureShield Nightly Renewal Tracker';
    public static final String CRON_DAILY_3AM = '0 0 3 * * ?';

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new RenewalTrackerBatch(), 200);
    }

    public static Id schedule() {
        return System.schedule(JOB_NAME, CRON_DAILY_3AM, new RenewalTrackerScheduler());
    }
}