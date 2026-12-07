@IsTest
private class QuoteTriggerHandlerTest {

    // Opportunities, each with a draft Quote syncing to it, built with one DML per object type
    private static List<Quote> createSyncedQuotes(String name, Integer count) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < count; i++) {
            accounts.add(new Account(Name = name + ' Customer ' + i));
        }
        insert accounts;

        List<Opportunity> opportunities = new List<Opportunity>();
        for (Integer i = 0; i < count; i++) {
            opportunities.add(new Opportunity(
                Name = name + ' ' + i,
                AccountId = accounts[i].Id,
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(30)
            ));
        }
        insert opportunities;

        List<Quote> quotes = new List<Quote>();
        for (Opportunity opp : opportunities) {
            quotes.add(new Quote(Name = opp.Name + ' Quote', OpportunityId = opp.Id, Status = 'Draft'));
        }
        insert quotes;

        List<Opportunity> links = new List<Opportunity>();
        for (Quote quote : quotes) {
            links.add(new Opportunity(Id = quote.OpportunityId, SyncedQuoteId = quote.Id));
        }
        update links;
        return quotes;
    }

    private static Quote createSyncedQuote(String name) {
        return createSyncedQuotes(name, 1)[0];
    }

    private static Opportunity reload(Id oppId) {
        return [SELECT StageName, IsWon, IsClosed FROM Opportunity WHERE Id = :oppId];
    }

    @IsTest
    static void acceptedQuoteClosesTheOpportunityAsWon() {
        Quote quote = createSyncedQuote('Accepted');

        Test.startTest();
        update new Quote(Id = quote.Id, Status = QuoteService.STATUS_ACCEPTED);
        Test.stopTest();

        Opportunity opp = reload(quote.OpportunityId);
        Assert.areEqual('Closed Won', opp.StageName);
        Assert.isTrue(opp.IsWon);
    }

    @IsTest
    static void deniedQuoteClosesTheOpportunityAsLost() {
        Quote quote = createSyncedQuote('Denied');

        update new Quote(Id = quote.Id, Status = QuoteService.STATUS_DENIED);

        Opportunity opp = reload(quote.OpportunityId);
        Assert.areEqual('Closed Lost', opp.StageName);
        Assert.isTrue(opp.IsClosed);
        Assert.isFalse(opp.IsWon);
    }

    @IsTest
    static void otherStatusChangesLeaveTheOpportunityOpen() {
        Quote quote = createSyncedQuote('Presented');

        update new Quote(Id = quote.Id, Status = 'Presented');

        Assert.areEqual('Prospecting', reload(quote.OpportunityId).StageName);
    }

    @IsTest
    static void quoteThatIsNotSyncingIsIgnored() {
        Quote syncing = createSyncedQuote('Two Quotes');
        Quote older = new Quote(Name = 'Older quote', OpportunityId = syncing.OpportunityId, Status = 'Draft');
        insert older;

        update new Quote(Id = older.Id, Status = QuoteService.STATUS_ACCEPTED);

        Assert.areEqual('Prospecting', reload(syncing.OpportunityId).StageName);
    }

    @IsTest
    static void closedOpportunityIsNotReopenedOrChanged() {
        Quote quote = createSyncedQuote('Already Lost');
        update new Opportunity(Id = quote.OpportunityId, StageName = 'Closed Lost');

        update new Quote(Id = quote.Id, Status = QuoteService.STATUS_ACCEPTED);

        Assert.areEqual('Closed Lost', reload(quote.OpportunityId).StageName);
    }

    @IsTest
    static void fiftyQuotesCloseTheirOpportunitiesTogether() {
        List<Quote> quotes = createSyncedQuotes('Bulk', 50);
        List<Quote> decisions = new List<Quote>();
        for (Quote quote : quotes) {
            decisions.add(new Quote(Id = quote.Id, Status = QuoteService.STATUS_ACCEPTED));
        }

        Test.startTest();
        update decisions;
        Test.stopTest();

        Assert.areEqual(50, [SELECT COUNT() FROM Opportunity WHERE StageName = 'Closed Won' AND Name LIKE 'Bulk %']);
    }

    @IsTest
    static void codeBypassSkipsTheHandler() {
        Quote quote = createSyncedQuote('Code Bypass');
        TriggerHandler.bypass('QuoteTriggerHandler');

        update new Quote(Id = quote.Id, Status = QuoteService.STATUS_ACCEPTED);

        Assert.areEqual('Prospecting', reload(quote.OpportunityId).StageName);
    }

    @IsTest
    static void customSettingBypassSkipsTheHandler() {
        Quote quote = createSyncedQuote('Setting Bypass');
        Trigger_Settings__c settings = Trigger_Settings__c.getOrgDefaults();
        settings.Bypass_Quote_Trigger__c = true;
        upsert settings;

        update new Quote(Id = quote.Id, Status = QuoteService.STATUS_ACCEPTED);

        Assert.areEqual('Prospecting', reload(quote.OpportunityId).StageName);
    }

    @IsTest
    static void failureToCloseIsReportedOnTheQuote() {
        Id oppId = '006000000000001AAA';
        Quote quote = new Quote(Name = 'In memory');
        Database.SaveResult failed = (Database.SaveResult) JSON.deserialize(
            '{"success":false,"id":null,"errors":[{"message":"Boom","statusCode":"FIELD_CUSTOM_VALIDATION_EXCEPTION","fields":[]}]}',
            Database.SaveResult.class
        );

        QuoteService.reportFailures(
            new List<Opportunity>{ new Opportunity(Id = oppId) },
            new List<Database.SaveResult>{ failed },
            new Map<Id, Quote>{ oppId => quote }
        );

        Assert.isTrue(quote.hasErrors());
        Assert.isTrue(quote.getErrors()[0].getMessage().contains('Boom'));
    }
}
