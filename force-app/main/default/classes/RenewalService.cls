// without sharing: nightly renewal tracking and policy cloning run as system processes
// across all active policies regardless of record ownership.
public without sharing class RenewalService {

    public class RenewalException extends Exception {}

    public static final String TRACKER_UPCOMING = 'Upcoming';
    public static final String TRACKER_REMINDER_SENT = 'Reminder Sent';
    public static final String TRACKER_RENEWED = 'Renewed';
    public static final String TRACKER_LAPSED = 'Lapsed';

    public static final Decimal NCB_STEP_PERCENT = 10;
    public static final Decimal NCB_MAX_PERCENT = 50;
    public static final Decimal CLAIM_FREE_DISCOUNT_PERCENT = 5;

    // Builds an upserted Renewal_Tracker__c record for an expiring Active policy
    public static Renewal_Tracker__c buildTracker(Policy__c policy, Renewal_Tracker__c existing, Date asOfDate) {
        Date renewalDue = policy.End_Date__c.addDays(1);
        Integer daysLeft = asOfDate.daysBetween(policy.End_Date__c);
        Boolean claimFree = policy.Claims_Count__c == null || policy.Claims_Count__c == 0;

        Decimal basePremium = policy.Annual_Premium__c == null ? 0 : policy.Annual_Premium__c;
        Decimal renewalPremium = claimFree
            ? (basePremium * (100 - CLAIM_FREE_DISCOUNT_PERCENT) / 100).setScale(2)
            : basePremium.setScale(2);

        Renewal_Tracker__c tracker = existing == null ? new Renewal_Tracker__c() : existing.clone(true, true, false, false);
        tracker.Policy__c = policy.Id;
        tracker.Tracker_Key__c = trackerKey(policy.Id, renewalDue);
        tracker.Renewal_Due_Date__c = renewalDue;
        tracker.Renewal_Premium__c = renewalPremium;
        tracker.Lapse_Risk_Score__c = calculateLapseRisk(policy, daysLeft);

        if (String.isBlank(tracker.Status__c)) {
            tracker.Status__c = TRACKER_UPCOMING;
        }

        Boolean sentNow = false;
        if (daysLeft <= 30 && !tracker.Reminder_30_Day_Sent__c) {
            tracker.Reminder_30_Day_Sent__c = true;
            sentNow = true;
        }
        if (daysLeft <= 15 && !tracker.Reminder_15_Day_Sent__c) {
            tracker.Reminder_15_Day_Sent__c = true;
            sentNow = true;
        }
        if (daysLeft <= 7 && !tracker.Reminder_7_Day_Sent__c) {
            tracker.Reminder_7_Day_Sent__c = true;
            sentNow = true;
        }
        if (sentNow) {
            tracker.Last_Reminder_Sent__c = Datetime.now();
            if (tracker.Status__c == TRACKER_UPCOMING) {
                tracker.Status__c = TRACKER_REMINDER_SENT;
            }
        }
        return tracker;
    }

    public static String trackerKey(Id policyId, Date renewalDueDate) {
        return String.valueOf(policyId) + '_' + String.valueOf(renewalDueDate);
    }

    // Score 0-100 driving Lapse_Risk_Band__c (High >= 70, Medium >= 40, Low < 40)
    public static Decimal calculateLapseRisk(Policy__c policy, Integer daysLeft) {
        Integer score = 20;
        if (daysLeft <= 7) {
            score += 40;
        } else if (daysLeft <= 15) {
            score += 25;
        } else if (daysLeft <= 30) {
            score += 10;
        }
        if (policy.Payment_Frequency__c == 'Monthly') {
            score += 15;
        }
        if (policy.Claims_Count__c != null && policy.Claims_Count__c > 0) {
            score += 10;
        }
        return Math.min(100, score);
    }

    // Converts an open Renewal_Tracker__c into a new 1-year Draft Policy__c with Renewal_Of__c populated
    @AuraEnabled
    public static Id renewPolicy(Id trackerId) {
        try {
            List<Renewal_Tracker__c> trackers = trackerId == null ? new List<Renewal_Tracker__c>() : [
                SELECT Id, Policy__c, Renewal_Due_Date__c, Renewal_Premium__c, Status__c
                FROM Renewal_Tracker__c
                WHERE Id = :trackerId
                LIMIT 1
            ];
            if (trackers.isEmpty()) {
                throw new RenewalException('Renewal tracker not found.');
            }
            Renewal_Tracker__c tracker = trackers[0];
            if (tracker.Status__c == TRACKER_RENEWED) {
                throw new RenewalException('This renewal has already been completed.');
            }

            Policy__c prior = [
                SELECT Id, Account__c, Agent__c, Primary_Contact__c, Product__c, Policy_Type__c, Plan_Tier__c,
                       Cover_Type__c, Sum_Insured__c, Annual_Premium__c, Payment_Frequency__c,
                       End_Date__c, Claims_Count__c, No_Claim_Bonus_Percent__c, Members_Count__c,
                       Waiting_Period_End_Date__c
                FROM Policy__c
                WHERE Id = :tracker.Policy__c
                LIMIT 1
            ];

            Boolean claimFree = prior.Claims_Count__c == null || prior.Claims_Count__c == 0;
            Decimal currentNcb = prior.No_Claim_Bonus_Percent__c == null ? 0 : prior.No_Claim_Bonus_Percent__c;
            Decimal nextNcb = claimFree ? Math.min(NCB_MAX_PERCENT, currentNcb + NCB_STEP_PERCENT) : 0;

            Date newStart = tracker.Renewal_Due_Date__c != null
                ? tracker.Renewal_Due_Date__c
                : prior.End_Date__c.addDays(1);
            Date newEnd = newStart.addYears(1).addDays(-1);
            Decimal annualPremium = tracker.Renewal_Premium__c != null ? tracker.Renewal_Premium__c : prior.Annual_Premium__c;
            String frequency = String.isBlank(prior.Payment_Frequency__c) ? 'Annual' : prior.Payment_Frequency__c;

            Policy__c renewed = new Policy__c(
                Account__c = prior.Account__c,
                Agent__c = prior.Agent__c,
                Primary_Contact__c = prior.Primary_Contact__c,
                Product__c = prior.Product__c,
                Policy_Type__c = prior.Policy_Type__c,
                Plan_Tier__c = prior.Plan_Tier__c,
                Cover_Type__c = prior.Cover_Type__c,
                Sum_Insured__c = prior.Sum_Insured__c,
                Annual_Premium__c = annualPremium,
                Payment_Frequency__c = frequency,
                Start_Date__c = newStart,
                End_Date__c = newEnd,
                No_Claim_Bonus_Percent__c = nextNcb,
                Renewal_Of__c = prior.Id,
                //Waiting_Period_End_Date__c = prior.Waiting_Period_End_Date__c,
                Status__c = PolicyService.STATUS_DRAFT
            );
            insert renewed;

            // Clone active Insured Parties onto the renewal policy (no 30-day initial waiting period on continuous renewal)
            List<Insured_Party__c> priorMembers = [
                SELECT RecordTypeId, Member_Name__c, Relationship__c, Date_of_Birth__c, Gender__c,
                       Is_Primary_Insured__c, Is_Smoker__c, Has_Pre_Existing_Condition__c, Pre_Existing_Conditions__c
                FROM Insured_Party__c
                WHERE Policy__c = :prior.Id AND Status__c = 'Active'
            ];
            List<Insured_Party__c> clonedMembers = new List<Insured_Party__c>();
            for (Insured_Party__c m : priorMembers) {
                Insured_Party__c copy = m.clone(false, true, false, false);
                copy.Policy__c = renewed.Id;
                copy.Status__c = 'Active';
                clonedMembers.add(copy);
            }
            if (!clonedMembers.isEmpty()) {
                insert clonedMembers;
            }

            // Clone active Coverages onto the renewal policy
            List<Coverage__c> priorCoverages = [
                SELECT Coverage_Type__c, Coverage_Amount__c, Premium_Share__c,
                       Deductible__c, Co_Pay_Percent__c, Waiting_Period_Days__c, Is_Active__c
                FROM Coverage__c
                WHERE Policy__c = :prior.Id AND Is_Active__c = true
            ];
            List<Coverage__c> clonedCoverages = new List<Coverage__c>();
            for (Coverage__c c : priorCoverages) {
                Coverage__c copy = c.clone(false, true, false, false);
                copy.Policy__c = renewed.Id;
                copy.Waiting_Period_Days__c = 0;
                clonedCoverages.add(copy);
            }
            if (!clonedCoverages.isEmpty()) {
                insert clonedCoverages;
            }

            // Create Installment #1 (Due) so paying it activates the policy & pays Renewal commission
            Integer periods = PaymentService.PERIODS_PER_YEAR.containsKey(frequency)
                ? PaymentService.PERIODS_PER_YEAR.get(frequency)
                : 1;
            insert new Premium_Payment__c(
                Policy__c = renewed.Id,
                Installment_Number__c = 1,
                Amount__c = (annualPremium / periods).setScale(2),
                Due_Date__c = newStart,
                Status__c = PaymentService.DUE
            );

            tracker.Status__c = TRACKER_RENEWED;
            update tracker;

            return renewed.Id;
        } catch (RenewalException e) {
            throw auraError(e.getMessage());
        } catch (DmlException e) {
            throw auraError(e.getDmlMessage(0));
        }
    }

    private static AuraHandledException auraError(String message) {
        AuraHandledException aura = new AuraHandledException(message);
        aura.setMessage(message);
        return aura;
    }
}