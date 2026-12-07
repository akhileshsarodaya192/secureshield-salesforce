@IsTest
private class QuoteControllerTest {

    // One product per plan tier in the standard price book, as the real org has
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

    private static List<String> valuesOf(List<QuoteController.Option> options) {
        List<String> values = new List<String>();
        for (QuoteController.Option option : options) {
            values.add(option.value);
        }
        return values;
    }

    @IsTest
    static void optionsComeFromPicklistsAndRateCard() {
        QuoteController.QuoteOptions options = QuoteController.getOptions();

        Assert.isTrue(new Set<String>(valuesOf(options.planTiers))
            .containsAll(new Set<String>{'Basic', 'Gold', 'Platinum'}));
        Assert.isTrue(new Set<String>(valuesOf(options.coverTypes))
            .containsAll(new Set<String>{'Individual', 'Family Floater'}));
        Assert.areEqual(new List<String>{'East', 'North', 'South', 'West'}, valuesOf(options.regions));
    }

    @IsTest
    static void individualQuoteUsesTheRateCard() {
        // Basic, 35, West = 8000 x 1.20
        QuoteController.QuoteResult r = QuoteController.getQuote('Basic', 'Individual', 35, 'West', null);

        Assert.areEqual(9600.00, r.premium);
        Assert.areEqual(300000, r.sumInsured);
        Assert.areEqual(8000, r.baseRate);
        Assert.areEqual(1.20, r.regionMultiplier);
        Assert.areEqual(0, r.memberLoadingPercent);
    }

    @IsTest
    static void floaterQuoteAddsMemberLoading() {
        // Basic, 35, West, 3 members = 8000 x 1.20 x (1 + 0.40 x 2)
        QuoteController.QuoteResult r = QuoteController.getQuote('Basic', 'Family Floater', 35, 'West', 3);

        Assert.areEqual(17280.00, r.premium);
        Assert.areEqual(80, r.memberLoadingPercent);
    }

    @IsTest
    static void noMatchingRateReachesTheScreenAsReadableError() {
        try {
            QuoteController.getQuote('Basic', 'Individual', 90, 'West', null);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('No premium rate found'));
        }
    }

    @IsTest
    static void floaterWithOneMemberIsRejected() {
        try {
            QuoteController.getQuote('Basic', 'Family Floater', 35, 'West', 1);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('at least 2 members'));
        }
    }

    private static Opportunity createOpportunity() {
        Account acc = new Account(Name = 'Quote Test Customer');
        insert acc;
        Opportunity opp = new Opportunity(
            Name = 'Quote Test Opportunity',
            AccountId = acc.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
        insert opp;
        return opp;
    }

    private static Opportunity reload(Id oppId) {
        return [
            SELECT Quote_Plan_Tier__c, Quote_Cover_Type__c, Quote_Region__c, Quote_Eldest_Age__c,
                   Quote_Member_Count__c, Quoted_Premium__c, Quoted_Sum_Insured__c, Quote_Saved_On__c
            FROM Opportunity WHERE Id = :oppId
        ];
    }

    @IsTest
    static void saveQuoteStoresTheQuoteOnTheOpportunity() {
        Opportunity opp = createOpportunity();

        Test.startTest();
        QuoteController.QuoteResult r =
            QuoteController.saveQuote(opp.Id, 'Basic', 'Family Floater', 35, 'West', 3);
        Test.stopTest();

        Opportunity saved = reload(opp.Id);
        Assert.areEqual(17280.00, r.premium);
        Assert.areEqual(17280.00, saved.Quoted_Premium__c);
        Assert.areEqual(300000, saved.Quoted_Sum_Insured__c);
        Assert.areEqual('Basic', saved.Quote_Plan_Tier__c);
        Assert.areEqual('Family Floater', saved.Quote_Cover_Type__c);
        Assert.areEqual('West', saved.Quote_Region__c);
        Assert.areEqual(35, saved.Quote_Eldest_Age__c);
        Assert.areEqual(3, saved.Quote_Member_Count__c);
        Assert.isNotNull(saved.Quote_Saved_On__c);

        Assert.isNotNull(r.quoteId);
        Assert.isNotNull(r.quoteNumber);
        List<Quote> createdQuotes = [
            SELECT Id, OpportunityId, Status, ExpirationDate
            FROM Quote
            WHERE OpportunityId = :opp.Id
        ];
        Assert.areEqual(1, createdQuotes.size());
        Assert.areEqual('Draft', createdQuotes[0].Status);

        // The quote keeps what the customer was quoted as real fields, not just text
        Quote snapshot = [
            SELECT Plan_Tier__c, Cover_Type__c, Region__c, Eldest_Age__c, Member_Count__c, Sum_Insured__c
            FROM Quote WHERE Id = :r.quoteId
        ];
        Assert.areEqual('Basic', snapshot.Plan_Tier__c);
        Assert.areEqual('Family Floater', snapshot.Cover_Type__c);
        Assert.areEqual('West', snapshot.Region__c);
        Assert.areEqual(35, snapshot.Eldest_Age__c);
        Assert.areEqual(3, snapshot.Member_Count__c);
        Assert.areEqual(300000, snapshot.Sum_Insured__c);

        // The premium is the line item, so it is also the Quote's total
        List<QuoteLineItem> lines = [SELECT UnitPrice, Quantity FROM QuoteLineItem WHERE QuoteId = :r.quoteId];
        Assert.areEqual(1, lines.size());
        Assert.areEqual(17280.00, lines[0].UnitPrice);
        Quote withTotal = [SELECT GrandTotal FROM Quote WHERE Id = :r.quoteId];
        Assert.areEqual(17280.00, withTotal.GrandTotal);

        // The synced quote's line item gives the Opportunity its Amount
        Opportunity withAmount = [SELECT Amount FROM Opportunity WHERE Id = :opp.Id];
        Assert.areEqual(17280.00, withAmount.Amount);
    }

    @IsTest
    static void savingAgainReplacesThePreviousQuote() {
        Opportunity opp = createOpportunity();
        QuoteController.QuoteResult first =
            QuoteController.saveQuote(opp.Id, 'Basic', 'Family Floater', 35, 'West', 3);

        QuoteController.QuoteResult r =
            QuoteController.saveQuote(opp.Id, 'Basic', 'Individual', 35, 'West', 4);

        Opportunity saved = [
            SELECT Quote_Plan_Tier__c, Quote_Cover_Type__c, Quote_Region__c, Quote_Eldest_Age__c,
                   Quote_Member_Count__c, Quoted_Premium__c, Quoted_Sum_Insured__c,
                   Quote_Saved_On__c, SyncedQuoteId
            FROM Opportunity WHERE Id = :opp.Id
        ];
        Assert.areEqual(9600.00, saved.Quoted_Premium__c);
        Assert.areEqual('Individual', saved.Quote_Cover_Type__c);
        Assert.isNull(saved.Quote_Member_Count__c, 'Member count is only kept for a floater');

        Assert.isNotNull(r.quoteId);
        Assert.isNotNull(r.quoteNumber);
        Assert.areNotEqual(first.quoteId, r.quoteId);
        Assert.areEqual(r.quoteId, saved.SyncedQuoteId);

        List<Quote> createdQuotes = [
            SELECT Id, OpportunityId, Status, ExpirationDate
            FROM Quote
            WHERE OpportunityId = :opp.Id
        ];
        Assert.areEqual(2, createdQuotes.size());

        // An individual quote keeps no member count
        Quote individual = [SELECT Cover_Type__c, Member_Count__c FROM Quote WHERE Id = :r.quoteId];
        Assert.areEqual('Individual', individual.Cover_Type__c);
        Assert.isNull(individual.Member_Count__c);

        // The new synced quote replaces the old one's products
        Opportunity withAmount = [SELECT Amount FROM Opportunity WHERE Id = :opp.Id];
        Assert.areEqual(9600.00, withAmount.Amount);
    }

    @IsTest
    static void failedQuoteLeavesTheOpportunityUntouched() {
        Opportunity opp = createOpportunity();

        try {
            QuoteController.saveQuote(opp.Id, 'Basic', 'Individual', 90, 'West', null);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('No premium rate found'));
        }

        Opportunity saved = reload(opp.Id);
        Assert.isNull(saved.Quoted_Premium__c);
        Assert.isNull(saved.Quote_Saved_On__c);
    }

    @IsTest
    static void quoteCannotBeSavedOnANonOpportunity() {
        Account acc = new Account(Name = 'Not An Opportunity');
        insert acc;

        try {
            QuoteController.saveQuote(acc.Id, 'Basic', 'Individual', 35, 'West', null);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Opportunity'));
        }
    }

    @IsTest
    static void missingProductStopsTheQuoteBeforeAnythingIsSaved() {
        Opportunity opp = createOpportunity();
        delete [SELECT Id FROM PricebookEntry WHERE Product2.ProductCode = 'HEALTH-GOLD'];

        try {
            QuoteController.saveQuote(opp.Id, 'Gold', 'Individual', 35, 'West', null);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('HEALTH-GOLD'));
        }

        Assert.areEqual(0, [SELECT COUNT() FROM Quote WHERE OpportunityId = :opp.Id]);
        Assert.isNull(reload(opp.Id).Quoted_Premium__c);
    }

    @IsTest
    static void quoteIsAddressedToThePrimaryContact() {
        Opportunity opp = createOpportunity();
        Contact customer = new Contact(LastName = 'Quote Contact', AccountId = opp.AccountId);
        insert customer;
        insert new OpportunityContactRole(
            OpportunityId = opp.Id, ContactId = customer.Id, IsPrimary = true
        );

        QuoteController.QuoteResult r = QuoteController.saveQuote(opp.Id, 'Basic', 'Individual', 35, 'West', null);

        Quote created = [SELECT ContactId FROM Quote WHERE Id = :r.quoteId];
        Assert.areEqual(customer.Id, created.ContactId);
    }

    @IsTest
    static void deletedOpportunityIsReported() {
        Opportunity opp = createOpportunity();
        Id deletedId = opp.Id;
        delete opp;

        try {
            QuoteController.saveQuote(deletedId, 'Basic', 'Individual', 35, 'West', null);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Opportunity not found'));
        }
    }
}
