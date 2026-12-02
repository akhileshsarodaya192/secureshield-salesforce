@IsTest
private class PremiumCalculatorTest {

    // Reads your real Premium_Rate__mdt rows (the 48-row Health CSV)
    @IsTest
    static void individualUsesLoadedCustomMetadata() {
        // Basic, 35, West = 8000 x 1.20
        Assert.areEqual(9600.00, PremiumCalculator.calculate('Basic', 'Individual', 35, 'West', 1));
        // Gold, 25, North = 7500 x 1.15
        Assert.areEqual(8625.00, PremiumCalculator.calculate('Gold', 'Individual', 25, 'North', 1));
    }

    @IsTest
    static void floaterAddsLoadingPerExtraMember() {
        // Basic, 35, West, 3 members = 8000 x 1.20 x (1 + 0.40 x 2)
        Assert.areEqual(17280.00, PremiumCalculator.calculate('Basic', 'Family Floater', 35, 'West', 3));
        // Platinum, 50, South, 4 members = 30000 x 1.00 x (1 + 0.30 x 3)
        Assert.areEqual(57000.00, PremiumCalculator.calculate('Platinum', 'Family Floater', 50, 'South', 4));
    }

    @IsTest
    static void quoteReturnsSumInsuredAndBreakdown() {
        PremiumCalculator.PremiumQuote q = PremiumCalculator.quote('Basic', 'Family Floater', 35, 'West', 3);
        Assert.areEqual(300000, q.sumInsured);
        Assert.areEqual(8000, q.baseRate);
        Assert.areEqual(1.20, q.regionMultiplier);
        Assert.areEqual(80, q.memberLoadingPercent);
        Assert.areEqual(17280.00, q.premium);
    }

    @IsTest
    static void individualIgnoresMemberCount() {
        Assert.areEqual(
            PremiumCalculator.calculate('Gold', 'Individual', 40, 'East', 1),
            PremiumCalculator.calculate('Gold', 'Individual', 40, 'East', 5));
    }

    @IsTest
    static void usesInjectedRates() {
        PremiumCalculator.rateOverride = new List<Premium_Rate__mdt>{
            new Premium_Rate__mdt(
                Policy_Type__c = 'Health', Plan_Tier__c = 'Gold', Region__c = 'West',
                Min_Age__c = 18, Max_Age__c = 30,
                Base_Rate__c = 1000, Risk_Multiplier__c = 1.5,
                Sum_Insured__c = 500000, Additional_Member_Loading__c = 20)
        };
        Assert.areEqual(1500.00, PremiumCalculator.calculate('Gold', 'Individual', 25, 'West', 1));
        // 1000 x 1.5 x (1 + 0.20 x 2)
        Assert.areEqual(2100.00, PremiumCalculator.calculate('Gold', 'Family Floater', 25, 'West', 3));
    }

    @IsTest
    static void throwsWhenNoRateMatches() {
        PremiumCalculator.rateOverride = new List<Premium_Rate__mdt>();
        try {
            PremiumCalculator.calculate('Basic', 'Individual', 35, 'West', 1);
            Assert.fail('Expected PremiumException');
        } catch (PremiumCalculator.PremiumException e) {
            Assert.isTrue(e.getMessage().contains('No premium rate found'));
        }
    }

    @IsTest
    static void throwsWhenAgeIsOutsideEveryBand() {
        try {
            PremiumCalculator.calculate('Basic', 'Individual', 90, 'West', 1);
            Assert.fail('Expected PremiumException');
        } catch (PremiumCalculator.PremiumException e) {
            Assert.isTrue(e.getMessage().contains('No premium rate found'));
        }
    }

    @IsTest
    static void throwsWhenFloaterHasOneMember() {
        try {
            PremiumCalculator.calculate('Basic', 'Family Floater', 35, 'West', 1);
            Assert.fail('Expected PremiumException');
        } catch (PremiumCalculator.PremiumException e) {
            Assert.isTrue(e.getMessage().contains('at least 2 members'));
        }
    }

    @IsTest
    static void throwsOnUnknownCoverType() {
        try {
            PremiumCalculator.calculate('Basic', 'Group', 35, 'West', 1);
            Assert.fail('Expected PremiumException');
        } catch (PremiumCalculator.PremiumException e) {
            Assert.isTrue(e.getMessage().contains('Unknown cover type'));
        }
    }

    @IsTest
    static void throwsWhenInputMissing() {
        try {
            PremiumCalculator.calculate('Basic', 'Individual', null, 'West', 1);
            Assert.fail('Expected PremiumException');
        } catch (PremiumCalculator.PremiumException e) {
            Assert.isTrue(e.getMessage().contains('required'));
        }
    }
}
