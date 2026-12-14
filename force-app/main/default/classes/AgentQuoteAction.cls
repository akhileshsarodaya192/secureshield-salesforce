public with sharing class AgentQuoteAction {

    public class Request {
        @InvocableVariable(
            required=true
            label='Plan Tier'
            description='Health insurance plan tier: Basic, Gold, or Platinum'
        )
        public String planTier;

        @InvocableVariable(
            required=true
            label='Cover Type'
            description='Coverage type: Individual or Family Floater'
        )
        public String coverType;

        @InvocableVariable(
            required=true
            label='Eldest Member Age'
            description='Age in years of the eldest insured member (18 to 75)'
        )
        public Integer eldestAge;

        @InvocableVariable(
            required=true
            label='Region'
            description='Pricing region: North, South, East, or West'
        )
        public String region;

        @InvocableVariable(
            required=false
            label='Member Count'
            description='Total members covered (1 for Individual; 2 to 6 for Family Floater)'
        )
        public Integer memberCount;
    }

    public class Response {
        @InvocableVariable(label='Annual Premium')
        public Decimal annualPremium;

        @InvocableVariable(label='Sum Insured')
        public Decimal sumInsured;

        @InvocableVariable(label='Summary Message')
        public String message;
    }

    @InvocableMethod(
        label='Calculate SecureShield Health Quote'
        description='Calculates an annual health insurance premium and sum insured based on Plan Tier (Basic, Gold, Platinum), Cover Type (Individual, Family Floater), Eldest Member Age (18-75), Region (North, South, East, West), and Member Count.'
    )
    public static List<Response> calculateQuote(List<Request> requests) {
        List<Response> results = new List<Response>();
        for (Request req : requests) {
            Response res = new Response();
            try {
                Integer effectiveMembers = (req.coverType == PremiumCalculator.COVER_INDIVIDUAL)
                    ? 1
                    : req.memberCount;

                PremiumCalculator.PremiumQuote q = PremiumCalculator.quote(
                    req.planTier,
                    req.coverType,
                    req.eldestAge,
                    req.region,
                    effectiveMembers
                );
                res.annualPremium = q.premium;
                res.sumInsured = q.sumInsured;
                res.message = 'Quote calculated: ' + req.planTier + ' (' + req.coverType + ') in '
                    + req.region + ' for age ' + req.eldestAge
                    + ' — Sum Insured: INR ' + q.sumInsured.format()
                    + ', Annual Premium: INR ' + q.premium.format();
            } catch (Exception e) {
                res.message = 'Unable to calculate quote: ' + e.getMessage();
            }
            results.add(res);
        }
        return results;
    }
}