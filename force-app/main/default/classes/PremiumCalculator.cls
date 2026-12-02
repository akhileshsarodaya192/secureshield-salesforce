public with sharing class PremiumCalculator {

    public class PremiumException extends Exception {}

    // Everything the quote builder needs from one calculation
    public class PremiumQuote {
        public Decimal premium;
        public Decimal sumInsured;
        public Decimal baseRate;
        public Decimal regionMultiplier;
        public Decimal memberLoadingPercent; // total loading applied, e.g. 80 for 3 members at 40% each extra
    }

    public static final String POLICY_TYPE = 'Health';
    public static final String COVER_INDIVIDUAL = 'Individual';
    public static final String COVER_FLOATER = 'Family Floater';

    // Custom metadata rows can't be inserted in tests, so tests inject them here
    @TestVisible
    private static List<Premium_Rate__mdt> rateOverride;

    private static List<Premium_Rate__mdt> getRates() {
        if (rateOverride != null) {
            return rateOverride;
        }
        // getAll() does not count against SOQL limits
        return Premium_Rate__mdt.getAll().values();
    }

    public static Decimal calculate(String planTier, String coverType, Integer eldestAge,
                                    String region, Integer memberCount) {
        return quote(planTier, coverType, eldestAge, region, memberCount).premium;
    }

    // Individual:      base x region multiplier
    // Family Floater:  base x region multiplier x (1 + loading% x (members - 1))
    // The rate band is chosen by the ELDEST member's age.
    public static PremiumQuote quote(String planTier, String coverType, Integer eldestAge,
                                     String region, Integer memberCount) {
        if (String.isBlank(planTier) || String.isBlank(coverType)
            || eldestAge == null || String.isBlank(region)) {
            throw new PremiumException('Plan tier, cover type, eldest member age and region are required.');
        }

        Boolean isFloater = (coverType == COVER_FLOATER);
        if (!isFloater && coverType != COVER_INDIVIDUAL) {
            throw new PremiumException('Unknown cover type: ' + coverType + '.');
        }

        Integer members = isFloater ? (memberCount == null ? 0 : memberCount) : 1;
        if (isFloater && members < 2) {
            throw new PremiumException('A family floater needs at least 2 members.');
        }

        Premium_Rate__mdt rate = findRate(planTier, eldestAge, region);

        Decimal extraMembers = members - 1;
        Decimal loadingPercent = 0;
        if (isFloater && rate.Additional_Member_Loading__c != null) {
            loadingPercent = rate.Additional_Member_Loading__c * extraMembers;
        }

        PremiumQuote result = new PremiumQuote();
        result.baseRate = rate.Base_Rate__c;
        result.regionMultiplier = rate.Risk_Multiplier__c;
        result.memberLoadingPercent = loadingPercent;
        result.sumInsured = rate.Sum_Insured__c;
        result.premium = (rate.Base_Rate__c * rate.Risk_Multiplier__c * (1 + loadingPercent / 100))
            .setScale(2, RoundingMode.HALF_UP);
        return result;
    }

    private static Premium_Rate__mdt findRate(String planTier, Integer age, String region) {
        for (Premium_Rate__mdt rate : getRates()) {
            if (rate.Policy_Type__c == POLICY_TYPE
                && rate.Plan_Tier__c == planTier
                && rate.Region__c == region
                && rate.Min_Age__c <= age
                && rate.Max_Age__c >= age) {
                return rate;
            }
        }
        throw new PremiumException(
            'No premium rate found for ' + planTier + ' plan, age ' + age + ', region ' + region + '.');
    }
}
