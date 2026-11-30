public with sharing class PremiumCalculator {

    public class PremiumException extends Exception {}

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

    public static Decimal calculate(String policyType, Integer age, String region) {
        if (String.isBlank(policyType) || age == null || String.isBlank(region)) {
            throw new PremiumException('Policy type, age and region are required.');
        }
        for (Premium_Rate__mdt rate : getRates()) {
            if (rate.Policy_Type__c == policyType
                && rate.Region__c == region
                && rate.Min_Age__c <= age
                && rate.Max_Age__c >= age) {
                return (rate.Base_Rate__c * rate.Risk_Multiplier__c).setScale(2, RoundingMode.HALF_UP);
            }
        }
        throw new PremiumException(
            'No premium rate found for ' + policyType + ', age ' + age + ', region ' + region + '.');
    }
}