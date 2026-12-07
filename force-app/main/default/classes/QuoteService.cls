// When the customer decides on the quote that is syncing to an Opportunity, the
// Opportunity closes with it: Accepted -> Closed Won, Denied -> Closed Lost.
public with sharing class QuoteService {

    public static final String STATUS_ACCEPTED = 'Accepted';
    public static final String STATUS_DENIED = 'Denied';
    public static final String STAGE_WON = 'Closed Won';
    public static final String STAGE_LOST = 'Closed Lost';

    public static void closeOpportunities(List<Quote> newQuotes, Map<Id, Quote> oldQuotes) {
        // Only quotes whose status has just changed to a final decision
        Map<Id, Quote> decided = new Map<Id, Quote>();
        for (Quote quote : newQuotes) {
            Quote before = oldQuotes.get(quote.Id);
            Boolean isDecision = quote.Status == STATUS_ACCEPTED || quote.Status == STATUS_DENIED;
            if (before != null && quote.Status != before.Status && isDecision) {
                decided.put(quote.Id, quote);
            }
        }
        if (decided.isEmpty()) {
            return;
        }

        // Only the quote syncing to an Opportunity counts, and a closed Opportunity is never reopened
        List<Opportunity> toClose = new List<Opportunity>();
        Map<Id, Quote> quoteByOpportunity = new Map<Id, Quote>();
        for (Opportunity opp : [
            SELECT Id, SyncedQuoteId
            FROM Opportunity
            WHERE SyncedQuoteId IN :decided.keySet() AND IsClosed = false
        ]) {
            Quote quote = decided.get(opp.SyncedQuoteId);
            String stage = quote.Status == STATUS_ACCEPTED ? STAGE_WON : STAGE_LOST;
            toClose.add(new Opportunity(Id = opp.Id, StageName = stage));
            quoteByOpportunity.put(opp.Id, quote);
        }
        if (toClose.isEmpty()) {
            return;
        }
        reportFailures(toClose, Database.update(toClose, false), quoteByOpportunity);
    }

    // If the Opportunity cannot close, the quote's status change is refused with the reason
    @TestVisible
    private static void reportFailures(List<Opportunity> opportunities,
                                       List<Database.SaveResult> results,
                                       Map<Id, Quote> quoteByOpportunity) {
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                Quote quote = quoteByOpportunity.get(opportunities[i].Id);
                quote.addError('The Opportunity could not be closed: ' + results[i].getErrors()[0].getMessage());
            }
        }
    }
}
