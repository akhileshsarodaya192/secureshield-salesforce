@IsTest
public class TestDataFactory {

    public class TestDataException extends Exception {}

    private static Integer policySeq = 0;
    private static Boolean validationBypassed = false;

    // Policy validation rules count Insured Parties, and those cannot exist
    // before the policy does. Tests that create Active policies directly switch
    // the rules off through Trigger_Settings__c, the same switch admins use for data loads.
    public static void bypassValidationRules() {
        if (validationBypassed) {
            return;
        }
        Trigger_Settings__c settings = Trigger_Settings__c.getOrgDefaults();
        settings.Bypass_Validation_Rules__c = true;
        upsert settings;
        validationBypassed = true;
    }

    public static List<Account> createAccounts(Integer count, Boolean doInsert) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < count; i++) {
            accounts.add(new Account(Name = 'Test Customer ' + i));
        }
        if (doInsert) { insert accounts; }
        return accounts;
    }

    // Kept so existing tests keep compiling. SecureShield is Health only now.
    public static List<Policy__c> createPolicies(Integer count, Id accountId, String policyType, Boolean doInsert) {
        return createPolicies(count, accountId, policyType, 'Individual', doInsert);
    }

    // policyType must be 'Health'; coverType is 'Individual' or 'Family Floater'
    public static List<Policy__c> createPolicies(Integer count, Id accountId, String policyType,
                                                 String coverType, Boolean doInsert) {
        if (policyType != 'Health') {
            throw new TestDataException('SecureShield is Health only. Unsupported policy type: ' + policyType);
        }
        bypassValidationRules();

        List<Policy__c> policies = new List<Policy__c>();
        for (Integer i = 0; i < count; i++) {
            policySeq++;
            policies.add(new Policy__c(
                Policy_Number__c = 'TST-' + String.valueOf(policySeq).leftPad(6, '0'),
                Account__c = accountId,
                Policy_Type__c = 'Health',
                Cover_Type__c = coverType,
                Plan_Tier__c = 'Gold',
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

    // Policies must already be inserted. Creates perPolicy members each (max 6).
    public static List<Insured_Party__c> createMembers(List<Policy__c> policies, Integer perPolicy, Boolean doInsert) {
        List<String> relationships = new List<String>{'Self', 'Spouse', 'Son', 'Daughter', 'Father', 'Mother'};
        if (perPolicy < 1 || perPolicy > relationships.size()) {
            throw new TestDataException('perPolicy must be between 1 and ' + relationships.size());
        }
        Id memberRtId = Schema.SObjectType.Insured_Party__c
            .getRecordTypeInfosByDeveloperName().get('Member').getRecordTypeId();

        List<Insured_Party__c> members = new List<Insured_Party__c>();
        for (Policy__c p : policies) {
            for (Integer i = 0; i < perPolicy; i++) {
                members.add(new Insured_Party__c(
                    Policy__c = p.Id,
                    RecordTypeId = memberRtId,
                    Member_Name__c = 'Test Member ' + i,
                    Relationship__c = relationships[i],
                    Date_of_Birth__c = Date.today().addYears(-35 + (i * 5)),
                    Is_Primary_Insured__c = (i == 0),
                    Status__c = 'Active'
                ));
            }
        }
        if (doInsert) { insert members; }
        return members;
    }

    // Policies must already be inserted
    public static List<Coverage__c> createCoverages(List<Policy__c> policies, Boolean doInsert) {
        List<Coverage__c> coverages = new List<Coverage__c>();
        for (Policy__c p : policies) {
            coverages.add(new Coverage__c(
                Policy__c = p.Id,
                Coverage_Type__c = 'Hospitalization',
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
        List<Policy__c> toActivate = new List<Policy__c>();
        for (Policy__c p : policies) {
            if (p.Id != null && p.Status__c != PolicyService.STATUS_ACTIVE) {
                p.Status__c = PolicyService.STATUS_ACTIVE;
                toActivate.add(new Policy__c(Id = p.Id, Status__c = PolicyService.STATUS_ACTIVE));
            }
        }
        if (!toActivate.isEmpty()) {
            update toActivate;
        }

        List<Claim__c> claims = new List<Claim__c>();
        for (Policy__c p : policies) {
            claims.add(new Claim__c(
                Policy__c = p.Id,
                Claim_Type__c = 'Reimbursement',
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
