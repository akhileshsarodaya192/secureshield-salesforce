public with sharing class QuoteController {

    // Each plan tier has one Product2 whose ProductCode is this prefix + the tier in capitals
    @TestVisible private static final String PRODUCT_CODE_PREFIX = 'HEALTH-';

    public class Option {
        @AuraEnabled public String label;
        @AuraEnabled public String value;

        public Option(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    public class QuoteOptions {
        @AuraEnabled public List<Option> planTiers = new List<Option>();
        @AuraEnabled public List<Option> coverTypes = new List<Option>();
        @AuraEnabled public List<Option> regions = new List<Option>();
    }

    public class QuoteResult {
        @AuraEnabled public Id quoteId;
        @AuraEnabled public String quoteNumber;
        @AuraEnabled public Decimal premium;
        @AuraEnabled public Decimal sumInsured;
        @AuraEnabled public Decimal baseRate;
        @AuraEnabled public Decimal regionMultiplier;
        @AuraEnabled public Decimal memberLoadingPercent;
    }

    @AuraEnabled(cacheable=true)
    public static QuoteOptions getOptions() {
        QuoteOptions options = new QuoteOptions();

        for (Schema.PicklistEntry entry : Policy__c.Plan_Tier__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                options.planTiers.add(new Option(entry.getLabel(), entry.getValue()));
            }
        }
        for (Schema.PicklistEntry entry : Policy__c.Cover_Type__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                options.coverTypes.add(new Option(entry.getLabel(), entry.getValue()));
            }
        }

        Set<String> regionNames = new Set<String>();
        for (Premium_Rate__mdt rate : Premium_Rate__mdt.getAll().values()) {
            if (rate.Policy_Type__c == PremiumCalculator.POLICY_TYPE && rate.Region__c != null) {
                regionNames.add(rate.Region__c);
            }
        }
        List<String> sortedRegions = new List<String>(regionNames);
        sortedRegions.sort();
        for (String region : sortedRegions) {
            options.regions.add(new Option(region, region));
        }
        return options;
    }

    @AuraEnabled
    public static QuoteResult getQuote(String planTier, String coverType, Integer eldestAge,
                                       String region, Integer memberCount) {
        try {
            PremiumCalculator.PremiumQuote quote =
                PremiumCalculator.quote(planTier, coverType, eldestAge, region, memberCount);

            QuoteResult result = new QuoteResult();
            result.premium = quote.premium;
            result.sumInsured = quote.sumInsured;
            result.baseRate = quote.baseRate;
            result.regionMultiplier = quote.regionMultiplier;
            result.memberLoadingPercent = quote.memberLoadingPercent;
            return result;
        } catch (PremiumCalculator.PremiumException e) {
            throw buildAuraException(e.getMessage());
        }
    }

    @AuraEnabled
    public static QuoteResult saveQuote(Id opportunityId, String planTier, String coverType,
                                        Integer eldestAge, String region, Integer memberCount) {
        if (opportunityId == null || opportunityId.getSObjectType() != Opportunity.SObjectType) {
            throw buildAuraException('A quote can only be saved on an Opportunity.');
        }

        QuoteResult result = getQuote(planTier, coverType, eldestAge, region, memberCount);

        List<Opportunity> opps = [
            SELECT Id, Name, Pricebook2Id, AccountId,
                   (SELECT ContactId FROM OpportunityContactRoles WHERE IsPrimary = true LIMIT 1)
            FROM Opportunity
            WHERE Id = :opportunityId
            WITH USER_MODE
            LIMIT 1
        ];
        if (opps.isEmpty()) {
            throw buildAuraException('Opportunity not found.');
        }
        Opportunity existingOpp = opps[0];

        // Use the Opportunity's price book, or the Standard Price Book if it has none yet
        Id pricebookId = existingOpp.Pricebook2Id != null ? existingOpp.Pricebook2Id : standardPricebookId();

        // Found before anything is saved, so a missing product never leaves a half-made quote
        PricebookEntry healthEntry = findHealthEntry(pricebookId, planTier);

        Id primaryContactId = existingOpp.OpportunityContactRoles.isEmpty()
            ? null
            : existingOpp.OpportunityContactRoles[0].ContactId;

        Savepoint sp = Database.setSavepoint();
        try {
            // 1. Create the standard Quote record
            Quote newQuote = new Quote(
                Name = existingOpp.Name + ' - ' + planTier + ' (' + coverType + ')',
                OpportunityId = opportunityId,
                Pricebook2Id = pricebookId,
                ContactId = primaryContactId,
                Status = 'Draft',
                ExpirationDate = Date.today().addDays(30),
                Plan_Tier__c = planTier,
                Cover_Type__c = coverType,
                Region__c = region,
                Eldest_Age__c = eldestAge,
                Member_Count__c = coverType == PremiumCalculator.COVER_FLOATER ? memberCount : null,
                Sum_Insured__c = result.sumInsured,
                Description = 'Plan: ' + planTier + ' | Cover: ' + coverType
                    + ' | Region: ' + region + ' | Sum Insured: ' + result.sumInsured
                    + ' | Annual Premium: ' + result.premium
            );
            insert newQuote;

            // 2. The premium becomes the line item, so the Quote's Grand Total is the premium
            insert new QuoteLineItem(
                QuoteId = newQuote.Id,
                PricebookEntryId = healthEntry.Id,
                Quantity = 1,
                UnitPrice = result.premium
            );

            // 3. Update the Opportunity quote fields and link SyncedQuoteId
            Opportunity oppToUpdate = new Opportunity(
                Id = opportunityId,
                Pricebook2Id = pricebookId,
                SyncedQuoteId = newQuote.Id,
                Quote_Plan_Tier__c = planTier,
                Quote_Cover_Type__c = coverType,
                Quote_Region__c = region,
                Quote_Eldest_Age__c = eldestAge,
                Quote_Member_Count__c = coverType == PremiumCalculator.COVER_FLOATER ? memberCount : null,
                Quoted_Premium__c = result.premium,
                Quoted_Sum_Insured__c = result.sumInsured,
                Quote_Saved_On__c = System.now()
            );
            update oppToUpdate;

            Quote savedQuote = [SELECT Id, QuoteNumber FROM Quote WHERE Id = :newQuote.Id LIMIT 1];
            result.quoteId = savedQuote.Id;
            result.quoteNumber = savedQuote.QuoteNumber;
            return result;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw buildAuraException(e.getDmlMessage(0));
        }
    }

    private static Id standardPricebookId() {
        if (Test.isRunningTest()) {
            return Test.getStandardPricebookId();
        }
        List<Pricebook2> standard = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1];
        return standard.isEmpty() ? null : standard[0].Id;
    }

    private static PricebookEntry findHealthEntry(Id pricebookId, String planTier) {
        String productCode = PRODUCT_CODE_PREFIX + planTier.toUpperCase();
        List<PricebookEntry> entries = pricebookId == null
            ? new List<PricebookEntry>()
            : [
                SELECT Id
                FROM PricebookEntry
                WHERE Pricebook2Id = :pricebookId
                  AND IsActive = true
                  AND Product2.IsActive = true
                  AND Product2.ProductCode = :productCode
                LIMIT 1
            ];
        if (entries.isEmpty()) {
            throw buildAuraException('No active product with code ' + productCode
                + ' is in the price book. Add the Health products to the price book first.');
        }
        return entries[0];
    }

    private static AuraHandledException buildAuraException(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}