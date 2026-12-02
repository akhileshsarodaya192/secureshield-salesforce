public with sharing class PolicyLapseScheduler implements Schedulable {

    public static final String CRON_2AM_DAILY = '0 0 2 * * ?';
    public static final String JOB_NAME = 'SecureShield Nightly Policy Lapse Check';

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new PolicyLapseBatch(), 200);
    }

    // Safe to call repeatedly: removes the old schedule before creating a new one
    public static Id schedule() {
        for (CronTrigger ct : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME]) {
            System.abortJob(ct.Id);
        }
        return System.schedule(JOB_NAME, CRON_2AM_DAILY, new PolicyLapseScheduler());
    }
    
}