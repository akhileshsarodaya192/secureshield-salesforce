@IsTest
public class PaymentTestData {

    private static Integer seq = 0;

    // Draft health policies the way policy issuing leaves them: the members, a Coverage and
    // Installment 1 (Due). Nothing else is scheduled until Installment 1 is paid.
    public static List<Policy__c> draftPolicies(Integer count, String frequency, String coverType,
                                                Decimal premium, Integer memberCount) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < count; i++) {
            accounts.add(new Account(Name = 'Payment Customer ' + i));
        }
        insert accounts;

        Date start = Date.today();
        List<Policy__c> policies = new List<Policy__c>();
        for (Integer i = 0; i < count; i++) {
            seq++;
            policies.add(new Policy__c(
                Policy_Number__c = 'PAY-TST-' + String.valueOf(seq).leftPad(5, '0'),
                Account__c = accounts[i].Id,
                Policy_Type__c = 'Health',
                Plan_Tier__c = 'Basic',
                Cover_Type__c = coverType,
                Sum_Insured__c = 300000,
                Annual_Premium__c = premium,
                Payment_Frequency__c = frequency,
                Start_Date__c = start,
                End_Date__c = start.addYears(1).addDays(-1),
                Status__c = 'Draft'
            ));
        }
        insert policies;

        Id memberType = Schema.SObjectType.Insured_Party__c
            .getRecordTypeInfosByDeveloperName().get('Member').getRecordTypeId();
        List<Insured_Party__c> members = new List<Insured_Party__c>();
        List<Premium_Payment__c> firsts = new List<Premium_Payment__c>();
        Integer periods = PaymentService.PERIODS_PER_YEAR.get(frequency);
        for (Policy__c policy : policies) {
            for (Integer m = 0; m < memberCount; m++) {
                members.add(new Insured_Party__c(
                    Policy__c = policy.Id,
                    RecordTypeId = memberType,
                    Member_Name__c = 'Member ' + (m + 1),
                    Relationship__c = m == 0 ? 'Self' : 'Spouse',
                    Date_of_Birth__c = Date.today().addYears(-30),
                    Gender__c = 'Male',
                    Is_Primary_Insured__c = m == 0,
                    Status__c = 'Active'
                ));
            }
            firsts.add(new Premium_Payment__c(
                Policy__c = policy.Id,
                Installment_Number__c = 1,
                Amount__c = (premium / periods).setScale(2),
                Due_Date__c = start,
                Status__c = 'Due'
            ));
        }
        insert members;
        insert firsts;
        return policies;
    }

    public static Premium_Payment__c installment(Id policyId, Integer installmentNumber) {
        return [
            SELECT Id, Status__c, Amount__c, Late_Fee__c, Due_Date__c, Paid_Date__c, Payment_Method__c, Transaction_ID__c
            FROM Premium_Payment__c
            WHERE Policy__c = :policyId AND Installment_Number__c = :installmentNumber
        ];
    }

    public static List<Premium_Payment__c> schedule(Id policyId) {
        return [
            SELECT Id, Installment_Number__c, Amount__c, Due_Date__c, Status__c
            FROM Premium_Payment__c
            WHERE Policy__c = :policyId
            ORDER BY Installment_Number__c
        ];
    }

    public static Policy__c reload(Id policyId) {
        return [SELECT Status__c, Next_Due_Date__c, Start_Date__c FROM Policy__c WHERE Id = :policyId];
    }
}
