@IsTest
private class PolicyIssuanceServiceTest {

    @TestSetup
    static void makeHealthProducts() {
        List<Product2> products = new List<Product2>();
        for (String tier : new List<String>{'Basic', 'Gold', 'Platinum'}) {
            products.add(new Product2(
                Name = 'Health Insurance - ' + tier,
                ProductCode = QuoteController.PRODUCT_CODE_PREFIX + tier.toUpperCase(),
                IsActive = true
            ));
        }
        insert products;

        List<PricebookEntry> entries = new List<PricebookEntry>();
        for (Product2 product : products) {
            entries.add(new PricebookEntry(
                Pricebook2Id = Test.getStandardPricebookId(),
                Product2Id = product.Id,
                UnitPrice = 0,
                IsActive = true
            ));
        }
        insert entries;
    }

    // A quoted Opportunity. When accepted, the Quote trigger closes it as Won.
    private static Opportunity quotedOpportunity(String coverType, Integer memberCount, Boolean accept) {
        Account account = new Account(Name = 'Issue Customer');
        insert account;
        Opportunity opp = new Opportunity(
            Name = 'Issue Deal',
            AccountId = account.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
        insert opp;

        QuoteController.saveQuote(opp.Id, 'Basic', coverType, 35, 'West', memberCount);

        if (accept) {
            Quote quote = [SELECT Id FROM Quote WHERE OpportunityId = :opp.Id LIMIT 1];
            update new Quote(Id = quote.Id, Status = 'Accepted');
        }
        return opp;
    }

    private static PolicyIssuanceService.MemberInput member(String name, String relationship,
                                                           Integer age, Boolean primary) {
        PolicyIssuanceService.MemberInput input = new PolicyIssuanceService.MemberInput();
        input.memberName = name;
        input.relationship = relationship;
        input.dateOfBirth = Date.today().addYears(-age).addDays(-1);
        input.gender = 'Male';
        input.isPrimary = primary;
        return input;
    }

    private static List<PolicyIssuanceService.MemberInput> oneMember() {
        return new List<PolicyIssuanceService.MemberInput>{ member('Asha Rao', 'Self', 35, true) };
    }

    private static List<PolicyIssuanceService.MemberInput> threeMembers() {
        return new List<PolicyIssuanceService.MemberInput>{
            member('Asha Rao', 'Self', 35, true),
            member('Ravi Rao', 'Spouse', 33, false),
            member('Mira Rao', 'Daughter', 5, false)
        };
    }

    private static void assertIssueFails(Id oppId, Date start, String frequency,
                                         List<PolicyIssuanceService.MemberInput> members, String expected) {
        try {
            PolicyIssuanceService.issue(oppId, start, frequency, members);
            Assert.fail('Expected the policy to be refused');
        } catch (PolicyIssuanceService.IssueException e) {
            Assert.isTrue(e.getMessage().contains(expected),
                'Expected "' + expected + '" in: ' + e.getMessage());
        }
    }

    @IsTest
    static void individualPolicyIsIssuedDraftUntilPaid() {
        Opportunity opp = quotedOpportunity('Individual', null, true);
        Date start = Date.today().addDays(5);

        Test.startTest();
        PolicyIssuanceService.IssueResult result = PolicyIssuanceService.issue(opp.Id, start, null, oneMember());
        Test.stopTest();

        Policy__c policy = [
            SELECT Status__c, Account__c, Opportunity__c, Quote__c, Product__c, Plan_Tier__c, Cover_Type__c,
                   Policy_Type__c, Sum_Insured__c, Annual_Premium__c, Payment_Frequency__c, Start_Date__c,
                   End_Date__c, Policy_Number__c, Agent__c
            FROM Policy__c WHERE Id = :result.policyId
        ];
        Assert.areEqual('Draft', policy.Status__c);
        Assert.areEqual('Draft', result.status);
        Assert.areEqual(opp.AccountId, policy.Account__c);
        Assert.areEqual(opp.Id, policy.Opportunity__c);
        Assert.isNotNull(policy.Quote__c);
        Assert.isNotNull(policy.Product__c);
        Assert.areEqual('Basic', policy.Plan_Tier__c);
        Assert.areEqual('Individual', policy.Cover_Type__c);
        Assert.areEqual('Health', policy.Policy_Type__c);
        Assert.areEqual(300000, policy.Sum_Insured__c);
        Assert.areEqual(9600, policy.Annual_Premium__c);
        Assert.areEqual('Annual', policy.Payment_Frequency__c);
        Assert.areEqual(start, policy.Start_Date__c);
        Assert.areEqual(start.addYears(1).addDays(-1), policy.End_Date__c);
        Assert.isTrue(policy.Policy_Number__c.startsWith('POL-'));
        Assert.areEqual(UserInfo.getUserId(), policy.Agent__c);
        Assert.areEqual(policy.Policy_Number__c, result.policyNumber);

        List<Insured_Party__c> parties = [SELECT Member_Name__c, Is_Primary_Insured__c, Status__c FROM Insured_Party__c WHERE Policy__c = :policy.Id];
        Assert.areEqual(1, parties.size());
        Assert.isTrue(parties[0].Is_Primary_Insured__c);
        Assert.areEqual('Active', parties[0].Status__c);

        List<Coverage__c> coverages = [SELECT Coverage_Type__c, Coverage_Amount__c, Premium_Share__c FROM Coverage__c WHERE Policy__c = :policy.Id];
        Assert.areEqual(1, coverages.size());
        Assert.areEqual('Hospitalization', coverages[0].Coverage_Type__c);
        Assert.areEqual(300000, coverages[0].Coverage_Amount__c);
        Assert.areEqual(9600, coverages[0].Premium_Share__c);

        List<Premium_Payment__c> payments = [SELECT Installment_Number__c, Amount__c, Due_Date__c, Status__c FROM Premium_Payment__c WHERE Policy__c = :policy.Id];
        Assert.areEqual(1, payments.size());
        Assert.areEqual(1, payments[0].Installment_Number__c);
        Assert.areEqual(9600, payments[0].Amount__c);
        Assert.areEqual(start, payments[0].Due_Date__c);
        Assert.areEqual('Due', payments[0].Status__c);
    }

    @IsTest
    static void floaterPolicyKeepsEveryMember() {
        Opportunity opp = quotedOpportunity('Family Floater', 3, true);

        PolicyIssuanceService.IssueResult result = PolicyIssuanceService.issue(opp.Id, null, null, threeMembers());

        Policy__c policy = [SELECT Status__c, Annual_Premium__c, Members_Count__c FROM Policy__c WHERE Id = :result.policyId];
        Assert.areEqual('Draft', policy.Status__c);
        Assert.areEqual('Draft', result.status);
        Assert.areEqual(17280, policy.Annual_Premium__c);
        Assert.areEqual(3, policy.Members_Count__c);
        Assert.areEqual(3, result.memberCount);
    }

    @IsTest
    static void monthlyFrequencySplitsTheFirstPayment() {
        Opportunity opp = quotedOpportunity('Individual', null, true);

        PolicyIssuanceService.IssueResult result = PolicyIssuanceService.issue(opp.Id, null, 'Monthly', oneMember());

        Assert.areEqual(800.00, result.firstPaymentAmount);
        Premium_Payment__c payment = [SELECT Amount__c FROM Premium_Payment__c WHERE Policy__c = :result.policyId];
        Assert.areEqual(800.00, payment.Amount__c);
        Policy__c policy = [SELECT Annual_Premium__c FROM Policy__c WHERE Id = :result.policyId];
        Assert.areEqual(9600, policy.Annual_Premium__c);
    }

    @IsTest
    static void secondPolicyForTheSameOpportunityIsBlocked() {
        Opportunity opp = quotedOpportunity('Individual', null, true);
        PolicyIssuanceService.IssueResult first = PolicyIssuanceService.issue(opp.Id, null, null, oneMember());

        assertIssueFails(opp.Id, null, null, oneMember(), first.policyNumber);
        Assert.areEqual(1, [SELECT COUNT() FROM Policy__c WHERE Opportunity__c = :opp.Id]);
    }

    @IsTest
    static void openOpportunityIsBlocked() {
        Opportunity opp = quotedOpportunity('Individual', null, false);

        assertIssueFails(opp.Id, null, null, oneMember(), 'Closed Won');
        Assert.areEqual(0, [SELECT COUNT() FROM Policy__c]);
    }

    @IsTest
    static void idThatIsNotAnOpportunityIsReported() {
        Account account = new Account(Name = 'Wrong Object');
        insert account;

        assertIssueFails(account.Id, null, null, oneMember(), 'Opportunity not found');
    }

    @IsTest
    static void memberCountMustMatchTheQuote() {
        Opportunity opp = quotedOpportunity('Family Floater', 3, true);

        assertIssueFails(opp.Id, null, null, new List<PolicyIssuanceService.MemberInput>{
            member('Asha Rao', 'Self', 35, true),
            member('Ravi Rao', 'Spouse', 33, false)
        }, 'covers 3 member(s)');
        assertIssueFails(opp.Id, null, null, new List<PolicyIssuanceService.MemberInput>(), 'at least one member');
    }

    @IsTest
    static void eldestAgeMustMatchTheQuote() {
        Opportunity opp = quotedOpportunity('Individual', null, true);

        assertIssueFails(opp.Id, null, null, new List<PolicyIssuanceService.MemberInput>{
            member('Asha Rao', 'Self', 45, true)
        }, 'priced for age 35');
    }

    @IsTest
    static void exactlyOnePrimaryMemberIsRequired() {
        Opportunity opp = quotedOpportunity('Family Floater', 3, true);

        List<PolicyIssuanceService.MemberInput> none = threeMembers();
        none[0].isPrimary = false;
        assertIssueFails(opp.Id, null, null, none, 'exactly one primary');

        List<PolicyIssuanceService.MemberInput> two = threeMembers();
        two[1].isPrimary = true;
        assertIssueFails(opp.Id, null, null, two, 'exactly one primary');
    }

    @IsTest
    static void incompleteMemberDetailsAreRejected() {
        Opportunity opp = quotedOpportunity('Individual', null, true);

        List<PolicyIssuanceService.MemberInput> noName = oneMember();
        noName[0].memberName = '';
        assertIssueFails(opp.Id, null, null, noName, 'name and a relationship');

        List<PolicyIssuanceService.MemberInput> futureBirth = oneMember();
        futureBirth[0].dateOfBirth = Date.today().addDays(10);
        assertIssueFails(opp.Id, null, null, futureBirth, 'valid date of birth');
    }

    @IsTest
    static void startDateInThePastAndUnknownFrequencyAreRejected() {
        Opportunity opp = quotedOpportunity('Individual', null, true);

        assertIssueFails(opp.Id, Date.today().addDays(-1), null, oneMember(), 'past');
        assertIssueFails(opp.Id, null, 'Weekly', oneMember(), 'not supported');
    }

    @IsTest
    static void failureAfterThePolicyIsSavedLeavesNothingBehind() {
        Opportunity opp = quotedOpportunity('Individual', null, true);
        List<PolicyIssuanceService.MemberInput> members = oneMember();
        members[0].gender = 'Robot';   // not in the restricted picklist, so the member insert fails

        try {
            PolicyIssuanceService.issue(opp.Id, null, null, members);
            Assert.fail('Expected the member save to fail');
        } catch (PolicyIssuanceService.IssueException e) {
            Assert.isNotNull(e.getMessage());
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Policy__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM Insured_Party__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM Premium_Payment__c]);
    }

    @IsTest
    static void contextDescribesWhatTheScreenMustCollect() {
        Opportunity opp = quotedOpportunity('Family Floater', 3, true);

        PolicyIssuanceService.IssueContext context = PolicyIssuanceService.getContext(opp.Id);

        Assert.isNull(context.blockedReason);
        Assert.areEqual('Issue Deal', context.opportunityName);
        Assert.areEqual('Issue Customer', context.accountName);
        Assert.areEqual('Basic', context.planTier);
        Assert.areEqual('Family Floater', context.coverType);
        Assert.areEqual('West', context.region);
        Assert.areEqual(35, context.eldestAge);
        Assert.areEqual(3, context.requiredMembers);
        Assert.areEqual(17280, context.premium);
        Assert.areEqual(300000, context.sumInsured);

        Set<String> relationships = new Set<String>();
        for (PolicyIssuanceService.Option option : context.relationships) {
            relationships.add(option.value);
        }
        Assert.isTrue(relationships.containsAll(new Set<String>{'Self', 'Spouse', 'Child'}));

        Set<String> frequencies = new Set<String>();
        for (PolicyIssuanceService.Option option : context.paymentFrequencies) {
            frequencies.add(option.value);
        }
        Assert.isTrue(frequencies.contains('Annual'));
        Assert.isFalse(frequencies.contains('Yearly'), 'Yearly is an inactive value');
    }

    @IsTest
    static void contextExplainsWhyAnOpportunityIsBlocked() {
        Opportunity opp = quotedOpportunity('Individual', null, false);

        PolicyIssuanceService.IssueContext context = PolicyIssuanceService.getContext(opp.Id);

        Assert.isTrue(context.blockedReason.contains('Closed Won'));
    }

    @IsTest
    static void ageCountsOnlyCompletedYears() {
        Assert.areEqual(34, PolicyIssuanceService.ageOn(Date.newInstance(1990, 6, 15), Date.newInstance(2025, 6, 14)));
        Assert.areEqual(35, PolicyIssuanceService.ageOn(Date.newInstance(1990, 6, 15), Date.newInstance(2025, 6, 15)));
    }

    @IsTest
    static void expiredQuoteIsBlocked() {
        Opportunity opp = quotedOpportunity('Individual', null, true);
        Quote quote = [SELECT Id FROM Quote WHERE OpportunityId = :opp.Id LIMIT 1];
        update new Quote(Id = quote.Id, ExpirationDate = Date.today().addDays(-1));

        PolicyIssuanceService.IssueContext context = PolicyIssuanceService.getContext(opp.Id);
        Assert.isTrue(context.blockedReason.contains('expired'), context.blockedReason);

        assertIssueFails(opp.Id, null, null, oneMember(), 'expired');
        Assert.areEqual(0, [SELECT COUNT() FROM Policy__c]);
    }

    @IsTest
    static void staleRateCardPriceIsBlocked() {
        Opportunity opp = quotedOpportunity('Individual', null, true);

        // Simulate a rate-card increase after the quote was accepted (was 9600, now 12000)
        PremiumCalculator.rateOverride = new List<Premium_Rate__mdt>{
            new Premium_Rate__mdt(
                Policy_Type__c = 'Health', Plan_Tier__c = 'Basic', Region__c = 'West',
                Min_Age__c = 18, Max_Age__c = 45,
                Base_Rate__c = 10000, Risk_Multiplier__c = 1.20,
                Sum_Insured__c = 300000, Additional_Member_Loading__c = 40
            )
        };

        PolicyIssuanceService.IssueContext context = PolicyIssuanceService.getContext(opp.Id);
        Assert.isTrue(context.blockedReason.contains('Rates have changed'), context.blockedReason);

        assertIssueFails(opp.Id, null, null, oneMember(), 'Rates have changed');
        Assert.areEqual(0, [SELECT COUNT() FROM Policy__c]);
    }

    @IsTest
    static void removedRateBandIsBlocked() {
        Opportunity opp = quotedOpportunity('Individual', null, true);
        PremiumCalculator.rateOverride = new List<Premium_Rate__mdt>();

        assertIssueFails(opp.Id, null, null, oneMember(), 'can no longer be priced');
        Assert.areEqual(0, [SELECT COUNT() FROM Policy__c]);
    }
}