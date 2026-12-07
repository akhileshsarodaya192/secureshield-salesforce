public with sharing class PolicyIssuanceService {

    public class IssueException extends Exception {}

    @TestVisible private static final String STATUS_DRAFT = 'Draft';
    @TestVisible private static final String STATUS_ACTIVE = 'Active';
    @TestVisible private static final String PAYMENT_DUE = 'Due';
    @TestVisible private static final String DEFAULT_FREQUENCY = 'Annual';
    private static final String MEMBER_RECORD_TYPE = 'Member';

    // Number of instalments a year for each Payment Frequency value
    private static final Map<String, Integer> PERIODS_PER_YEAR = new Map<String, Integer>{
        'Monthly' => 12,
        'Quarterly' => 4,
        'Half-yearly' => 2,
        'Annual' => 1
    };

    public class MemberInput {
        @AuraEnabled public String memberName { get; set; }
        @AuraEnabled public String relationship { get; set; }
        @AuraEnabled public Date dateOfBirth { get; set; }
        @AuraEnabled public String gender { get; set; }
        @AuraEnabled public Boolean isPrimary { get; set; }
        @AuraEnabled public Boolean isSmoker { get; set; }
        @AuraEnabled public Boolean hasPreExistingCondition { get; set; }
        @AuraEnabled public String preExistingConditions { get; set; }
    }

    public class Option {
        @AuraEnabled public String label;
        @AuraEnabled public String value;

        public Option(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    // Everything the Issue Policy screen needs before the user types anything
    public class IssueContext {
        @AuraEnabled public String opportunityName;
        @AuraEnabled public String accountName;
        @AuraEnabled public String quoteNumber;
        @AuraEnabled public String planTier;
        @AuraEnabled public String coverType;
        @AuraEnabled public String region;
        @AuraEnabled public Integer eldestAge;
        @AuraEnabled public Integer requiredMembers;
        @AuraEnabled public Decimal premium;
        @AuraEnabled public Decimal sumInsured;
        @AuraEnabled public String blockedReason;
        @AuraEnabled public List<Option> relationships = new List<Option>();
        @AuraEnabled public List<Option> genders = new List<Option>();
        @AuraEnabled public List<Option> paymentFrequencies = new List<Option>();
    }

    public class IssueResult {
        @AuraEnabled public Id policyId;
        @AuraEnabled public String policyNumber;
        @AuraEnabled public Integer memberCount;
        @AuraEnabled public Decimal firstPaymentAmount;
        @AuraEnabled public Date firstPaymentDueDate;
    }

    // What was found for an Opportunity, gathered once and shared by the screen data and the issue
    private class Source {
        Opportunity opp;
        Quote quote;
        Policy__c existingPolicy;
        Id productId;
    }

    public static IssueContext getContext(Id opportunityId) {
        Source source = load(opportunityId);
        IssueContext context = new IssueContext();
        context.blockedReason = blockedReason(source);

        if (source.opp != null) {
            context.opportunityName = source.opp.Name;
            context.accountName = source.opp.Account.Name;
        }
        if (source.quote != null) {
            context.quoteNumber = source.quote.QuoteNumber;
            context.planTier = source.quote.Plan_Tier__c;
            context.coverType = source.quote.Cover_Type__c;
            context.region = source.quote.Region__c;
            context.eldestAge = source.quote.Eldest_Age__c == null ? null : source.quote.Eldest_Age__c.intValue();
            context.requiredMembers = requiredMembers(source.quote);
            context.premium = source.quote.GrandTotal;
            context.sumInsured = source.quote.Sum_Insured__c;
        }
        context.relationships = optionsOf(Insured_Party__c.Relationship__c.getDescribe());
        context.genders = optionsOf(Insured_Party__c.Gender__c.getDescribe());
        context.paymentFrequencies = optionsOf(Policy__c.Payment_Frequency__c.getDescribe());
        return context;
    }

    public static IssueResult issue(Id opportunityId, Date startDate, String paymentFrequency,
                                    List<MemberInput> members) {
        Source source = load(opportunityId);
        String blocked = blockedReason(source);
        if (blocked != null) {
            throw new IssueException(blocked);
        }

        Date start = startDate == null ? Date.today() : startDate;
        if (start < Date.today()) {
            throw new IssueException('The start date cannot be in the past.');
        }
        String frequency = String.isBlank(paymentFrequency) ? DEFAULT_FREQUENCY : paymentFrequency;
        if (!PERIODS_PER_YEAR.containsKey(frequency)) {
            throw new IssueException('Payment frequency ' + frequency + ' is not supported.');
        }
        validateMembers(source.quote, members);

        Quote quote = source.quote;
        Decimal premium = quote.GrandTotal;
        Decimal firstAmount = (premium / PERIODS_PER_YEAR.get(frequency)).setScale(2);

        Savepoint sp = Database.setSavepoint();
        try {
            // Draft first: the members need a policy to belong to
            Policy__c policy = new Policy__c(
                Policy_Number__c = newPolicyNumber(),
                Account__c = source.opp.AccountId,
                Opportunity__c = source.opp.Id,
                Quote__c = quote.Id,
                Product__c = source.productId,
                Primary_Contact__c = quote.ContactId,
                Agent__c = UserInfo.getUserId(),
                Policy_Type__c = PremiumCalculator.POLICY_TYPE,
                Plan_Tier__c = quote.Plan_Tier__c,
                Cover_Type__c = quote.Cover_Type__c,
                Sum_Insured__c = quote.Sum_Insured__c,
                Annual_Premium__c = premium,
                Payment_Frequency__c = frequency,
                Start_Date__c = start,
                End_Date__c = start.addYears(1).addDays(-1),
                Status__c = STATUS_DRAFT
            );
            insert policy;

            Id memberRecordType = Schema.SObjectType.Insured_Party__c
                .getRecordTypeInfosByDeveloperName().get(MEMBER_RECORD_TYPE).getRecordTypeId();
            List<Insured_Party__c> parties = new List<Insured_Party__c>();
            for (MemberInput input : members) {
                parties.add(new Insured_Party__c(
                    Policy__c = policy.Id,
                    RecordTypeId = memberRecordType,
                    Member_Name__c = input.memberName,
                    Relationship__c = input.relationship,
                    Date_of_Birth__c = input.dateOfBirth,
                    Gender__c = input.gender,
                    Is_Primary_Insured__c = input.isPrimary == true,
                    Is_Smoker__c = input.isSmoker == true,
                    Has_Pre_Existing_Condition__c = input.hasPreExistingCondition == true,
                    Pre_Existing_Conditions__c = input.preExistingConditions,
                    Status__c = STATUS_ACTIVE
                ));
            }
            insert parties;

            insert new Coverage__c(
                Policy__c = policy.Id,
                Coverage_Type__c = 'Hospitalization',
                Coverage_Amount__c = quote.Sum_Insured__c,
                Premium_Share__c = premium,
                Is_Active__c = true
            );

            insert new Premium_Payment__c(
                Policy__c = policy.Id,
                Installment_Number__c = 1,
                Amount__c = firstAmount,
                Due_Date__c = start,
                Status__c = PAYMENT_DUE
            );

            // Last, so the member rules on Active see the members saved above
            update new Policy__c(Id = policy.Id, Status__c = STATUS_ACTIVE);

            IssueResult result = new IssueResult();
            result.policyId = policy.Id;
            result.policyNumber = policy.Policy_Number__c;
            result.memberCount = parties.size();
            result.firstPaymentAmount = firstAmount;
            result.firstPaymentDueDate = start;
            return result;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new IssueException(e.getDmlMessage(0));
        }
    }

    private static Source load(Id opportunityId) {
        Source source = new Source();
        if (opportunityId == null || opportunityId.getSObjectType() != Opportunity.SObjectType) {
            return source;
        }
        List<Opportunity> opps = [
            SELECT Id, Name, AccountId, Account.Name, IsWon, SyncedQuoteId
            FROM Opportunity
            WHERE Id = :opportunityId
            LIMIT 1
        ];
        if (opps.isEmpty()) {
            return source;
        }
        source.opp = opps[0];

        List<Policy__c> existing = [
            SELECT Id, Policy_Number__c
            FROM Policy__c
            WHERE Opportunity__c = :opportunityId
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            source.existingPolicy = existing[0];
        }

        if (source.opp.SyncedQuoteId != null) {
            List<Quote> quotes = [
                SELECT Id, QuoteNumber, ContactId, GrandTotal, ExpirationDate, Plan_Tier__c, Cover_Type__c, Region__c,
                       Eldest_Age__c, Member_Count__c, Sum_Insured__c,
                       (SELECT Product2Id FROM QuoteLineItems LIMIT 1)
                FROM Quote
                WHERE Id = :source.opp.SyncedQuoteId
                LIMIT 1
            ];
            if (!quotes.isEmpty()) {
                source.quote = quotes[0];
                if (!quotes[0].QuoteLineItems.isEmpty()) {
                    source.productId = quotes[0].QuoteLineItems[0].Product2Id;
                }
            }
        }
        return source;
    }

    // The first reason a policy cannot be issued, or null when it can
    private static String blockedReason(Source source) {
        if (source.opp == null) {
            return 'Opportunity not found.';
        }
        if (source.existingPolicy != null) {
            return 'Policy ' + source.existingPolicy.Policy_Number__c + ' has already been issued for this Opportunity.';
        }
        if (!source.opp.IsWon) {
            return 'The Opportunity must be Closed Won before a policy is issued. Accept the quote first.';
        }
        if (source.quote == null) {
            return 'This Opportunity has no quote. Create one with Get Quote.';
        }
        if (source.quote.Plan_Tier__c == null || source.quote.Cover_Type__c == null
                || source.quote.Eldest_Age__c == null || source.quote.Sum_Insured__c == null) {
            return 'The quote has no plan details. Create a new quote with Get Quote.';
        }
        if (source.quote.GrandTotal == null || source.quote.GrandTotal <= 0) {
            return 'The quote has no premium. Create a new quote with Get Quote.';
        }
        if (source.quote.ExpirationDate != null && source.quote.ExpirationDate < Date.today()) {
            return 'This quote expired on ' + source.quote.ExpirationDate.format()
                + '. Create a new quote with Get Quote.';
        }
        try {
            Integer members = source.quote.Member_Count__c == null
                ? null
                : source.quote.Member_Count__c.intValue();
            PremiumCalculator.PremiumQuote currentQuote = PremiumCalculator.quote(
                source.quote.Plan_Tier__c,
                source.quote.Cover_Type__c,
                source.quote.Eldest_Age__c.intValue(),
                source.quote.Region__c,
                members
            );
            if (currentQuote.premium != source.quote.GrandTotal.setScale(2)) {
                return 'Rates have changed since this quote was created (quoted '
                    + source.quote.GrandTotal.setScale(2) + ', current rate ' + currentQuote.premium
                    + '). Create a new quote with Get Quote.';
            }
        } catch (PremiumCalculator.PremiumException e) {
            return 'This quote can no longer be priced (' + e.getMessage()
                + '). Create a new quote with Get Quote.';
        }
        return null;
    }

    private static Integer requiredMembers(Quote quote) {
        if (quote.Cover_Type__c == PremiumCalculator.COVER_FLOATER && quote.Member_Count__c != null) {
            return quote.Member_Count__c.intValue();
        }
        return 1;
    }

    private static void validateMembers(Quote quote, List<MemberInput> members) {
        if (members == null || members.isEmpty()) {
            throw new IssueException('Add at least one member.');
        }
        Integer required = requiredMembers(quote);
        if (members.size() != required) {
            throw new IssueException('This quote covers ' + required + ' member(s) but ' + members.size()
                + ' were entered. Change the members, or create a new quote.');
        }

        Integer primaries = 0;
        Integer eldest = 0;
        for (MemberInput input : members) {
            if (String.isBlank(input.memberName) || String.isBlank(input.relationship)) {
                throw new IssueException('Every member needs a name and a relationship.');
            }
            if (input.dateOfBirth == null || input.dateOfBirth > Date.today()) {
                throw new IssueException('Every member needs a valid date of birth: ' + input.memberName + '.');
            }
            if (input.isPrimary == true) {
                primaries++;
            }
            eldest = Math.max(eldest, ageOn(input.dateOfBirth, Date.today()));
        }
        if (primaries != 1) {
            throw new IssueException('Choose exactly one primary insured member.');
        }

        // The premium was priced on the eldest member's age, so the members must match it
        Integer quotedAge = quote.Eldest_Age__c.intValue();
        if (eldest != quotedAge) {
            throw new IssueException('The oldest member is ' + eldest + ' but the quote was priced for age '
                + quotedAge + '. Create a new quote for the correct age.');
        }
    }

    @TestVisible
    private static Integer ageOn(Date birthDate, Date onDate) {
        Integer age = onDate.year() - birthDate.year();
        if (onDate < birthDate.addYears(age)) {
            age--;
        }
        return age;
    }

    private static String newPolicyNumber() {
        String digits = String.valueOf(Math.abs(Crypto.getRandomInteger())).leftPad(6, '0');
        return 'POL-' + Datetime.now().format('yyyyMMdd') + '-' + digits.right(6);
    }

    private static List<Option> optionsOf(Schema.DescribeFieldResult field) {
        List<Option> options = new List<Option>();
        for (Schema.PicklistEntry entry : field.getPicklistValues()) {
            if (entry.isActive()) {
                options.add(new Option(entry.getLabel(), entry.getValue()));
            }
        }
        return options;
    }
}
