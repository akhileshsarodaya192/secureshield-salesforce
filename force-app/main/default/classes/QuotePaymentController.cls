public without sharing class QuotePaymentController {

    public class QuoteSummary {
        @AuraEnabled public Id quoteId;
        @AuraEnabled public String quoteNumber;
        @AuraEnabled public String planTier;
        @AuraEnabled public String coverType;
        @AuraEnabled public Decimal sumInsured;
        @AuraEnabled public Decimal grandTotal;
        @AuraEnabled public Date expirationDate;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean paymentCompleted;
        @AuraEnabled public String contactName;
    }

    @AuraEnabled(cacheable=true)
    public static QuoteSummary getQuoteDetails(Id quoteId) {
        if (quoteId == null) {
            throw new AuraHandledException('Quote ID is missing from the payment link.');
        }

        List<Quote> quotes = [
            SELECT Id, QuoteNumber, Plan_Tier__c, Cover_Type__c, Sum_Insured__c,
                   GrandTotal, ExpirationDate, Status, Payment_Completed__c,
                   Contact.Name
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];

        if (quotes.isEmpty()) {
            throw new AuraHandledException('Quote not found or link is invalid.');
        }

        Quote q = quotes[0];
        QuoteSummary res = new QuoteSummary();
        res.quoteId = q.Id;
        res.quoteNumber = q.QuoteNumber;
        res.planTier = q.Plan_Tier__c;
        res.coverType = q.Cover_Type__c;
        res.sumInsured = q.Sum_Insured__c;
        res.grandTotal = q.GrandTotal;
        res.expirationDate = q.ExpirationDate;
        res.status = q.Status;
        res.paymentCompleted = q.Payment_Completed__c == true;
        res.contactName = q.Contact?.Name;
        return res;
    }

    @AuraEnabled
    public static Id processPayment(Id quoteId, String paymentMethod, String transactionRef) {
        if (quoteId == null) {
            throw new AuraHandledException('Quote ID is required.');
        }
        String ref = String.isNotBlank(transactionRef)
            ? transactionRef
            : 'TXN-' + String.valueOf(Datetime.now().getTime());

        try {
            return QuotePaymentService.completeFirstPayment(quoteId, paymentMethod, ref);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }
}