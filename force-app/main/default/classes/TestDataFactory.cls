@IsTest
public class TestDataFactory {

    private static Integer policySeq = 0;

    public static List<Account> createAccounts(Integer count, Boolean doInsert) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < count; i++) {
            accounts.add(new Account(Name = 'Test Customer ' + i));
        }
        if (doInsert) { insert accounts; }
        return accounts;
    }

    // policyType: 'Health' or 'Motor'
    public static List<Policy__c> createPolicies(Integer count, Id accountId, String policyType, Boolean doInsert) {
        List<Policy__c> policies = new List<Policy__c>();
        for (Integer i = 0; i < count; i++) {
            policySeq++;
            policies.add(new Policy__c(
                Policy_Number__c = 'TST-' + String.valueOf(policySeq).leftPad(6, '0'),
                Account__c = accountId,
                Policy_Type__c = policyType,
                Status__c = 'Draft',
                Start_Date__c = Date.today().addMonths(-3),
                End_Date__c = Date.today().addMonths(9),
                Sum_Insured__c = 500000,
                Annual_Premium__c = 12000,
                Payment_Frequency__c = 'Annual',
                Agent__c = UserInfo.getUserId()
            ));
        }
        if (doInsert) { insert policies; }
        return policies;
    }

    // Policies must already be inserted
    public static List<Coverage__c> createCoverages(List<Policy__c> policies, Boolean doInsert) {
        List<Coverage__c> coverages = new List<Coverage__c>();
        for (Policy__c p : policies) {
            coverages.add(new Coverage__c(
                Policy__c = p.Id,
                Coverage_Type__c = (p.Policy_Type__c == 'Motor') ? 'Own Damage' : 'Hospitalization',
                Coverage_Amount__c = 300000,
                Deductible__c = 5000,
                Premium_Share__c = 8000
            ));
        }
        if (doInsert) { insert coverages; }
        return coverages;
    }

    // Policies must already be inserted
    public static List<Claim__c> createClaims(List<Policy__c> policies, Boolean doInsert) {
        List<Claim__c> claims = new List<Claim__c>();
        for (Policy__c p : policies) {
            claims.add(new Claim__c(
                Policy__c = p.Id,
                Claim_Type__c = (p.Policy_Type__c == 'Motor') ? 'Own Damage' : 'Reimbursement',
                Status__c = 'Submitted',
                Incident_Date__c = Date.today().addDays(-5),
                Claimed_Amount__c = 50000
            ));
        }
        if (doInsert) { insert claims; }
        return claims;
    }
        // Policies must already be inserted
    public static List<Premium_Payment__c> createPayments(List<Policy__c> policies, Date dueDate, String status, Boolean doInsert) {
        List<Premium_Payment__c> payments = new List<Premium_Payment__c>();
        for (Policy__c p : policies) {
            payments.add(new Premium_Payment__c(
                Policy__c = p.Id,
                Installment_Number__c = 1,
                Amount__c = 3000,
                Due_Date__c = dueDate,
                Status__c = status
            ));
        }
        if (doInsert) { insert payments; }
        return payments;
    }
}