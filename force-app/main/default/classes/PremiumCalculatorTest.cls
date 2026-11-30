@IsTest
private class PremiumCalculatorTest {

    @IsTest
    static void usesLoadedCustomMetadata() {
        // Health, 35, West = 9500 x 1.20
        Assert.areEqual(11400.00, PremiumCalculator.calculate('Health', 35, 'West'));
        // Motor, 25, North = 12000 x 1.20
        Assert.areEqual(14400.00, PremiumCalculator.calculate('Motor', 25, 'North'));
    }

    @IsTest
    static void usesInjectedRates() {
        PremiumCalculator.rateOverride = new List<Premium_Rate__mdt>{
            new Premium_Rate__mdt(
                Policy_Type__c = 'Health', Region__c = 'West',
                Min_Age__c = 18, Max_Age__c = 30,
                Base_Rate__c = 1000, Risk_Multiplier__c = 1.5)
        };
        Assert.areEqual(1500.00, PremiumCalculator.calculate('Health', 25, 'West'));
    }

    @IsTest
    static void throwsWhenNoRateMatches() {
        PremiumCalculator.rateOverride = new List<Premium_Rate__mdt>();
        try {
            PremiumCalculator.calculate('Health', 35, 'West');
            Assert.fail('Expected PremiumException');
        } catch (PremiumCalculator.PremiumException e) {
            Assert.isTrue(e.getMessage().contains('No premium rate found'));
        }
    }

    @IsTest
    static void throwsWhenInputMissing() {
        try {
            PremiumCalculator.calculate('Health', null, 'West');
            Assert.fail('Expected PremiumException');
        } catch (PremiumCalculator.PremiumException e) {
            Assert.isTrue(e.getMessage().contains('required'));
        }
    }
}