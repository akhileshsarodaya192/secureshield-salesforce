public with sharing class AgentRenewalAction {

    public class Request {
        @InvocableVariable(
            required=true
            label='Policy Number or Name'
            description='The Policy Name (e.g., POL-000003) or Policy Number (e.g., POL-20261207-000164) to renew'
        )
        public String policyIdentifier;
    }

    public class Response {
        @InvocableVariable(label='Success')
        public Boolean isSuccess;

        @InvocableVariable(label='New Renewal Policy Id')
        public Id renewedPolicyId;

        @InvocableVariable(label='New Renewal Policy Name')
        public String renewedPolicyName;

        @InvocableVariable(label='Renewal Premium')
        public Decimal renewalPremium;

        @InvocableVariable(label='Message')
        public String message;
    }

    @InvocableMethod(
        label='Renew SecureShield Policy'
        description='Finds an open Renewal Tracker for the specified policy and creates a 1-year Draft renewal policy with continuous coverage, cloned members, and No-Claim Bonus.'
    )
    public static List<Response> renewPolicyByNumber(List<Request> requests) {
        List<Response> results = new List<Response>();
        for (Request req : requests) {
            Response res = new Response();
            try {
                List<Renewal_Tracker__c> trackers = [
                    SELECT Id, Name, Policy__r.Name, Renewal_Premium__c, Status__c
                    FROM Renewal_Tracker__c
                    WHERE (Policy__r.Name = :req.policyIdentifier OR Policy__r.Policy_Number__c = :req.policyIdentifier)
                      AND Status__c != :RenewalService.TRACKER_RENEWED
                    ORDER BY CreatedDate DESC
                    LIMIT 1
                ];
                if (trackers.isEmpty()) {
                    res.isSuccess = false;
                    res.message = 'No open Renewal Tracker found for policy ' + req.policyIdentifier + '.';
                } else {
                    Renewal_Tracker__c tracker = trackers[0];
                    Id newPolicyId = RenewalService.renewPolicy(tracker.Id);
                    Policy__c newPol = [
                        SELECT Name, Annual_Premium__c, No_Claim_Bonus_Percent__c
                        FROM Policy__c
                        WHERE Id = :newPolicyId
                        LIMIT 1
                    ];
                    res.isSuccess = true;
                    res.renewedPolicyId = newPolicyId;
                    res.renewedPolicyName = newPol.Name;
                    res.renewalPremium = newPol.Annual_Premium__c;
                    res.message = 'Renewed ' + tracker.Policy__r.Name + ' into Draft policy ' + newPol.Name
                        + ' (Annual Premium: INR ' + newPol.Annual_Premium__c.format()
                        + ', NCB: ' + newPol.No_Claim_Bonus_Percent__c + '%). Installment #1 is ready for payment.';
                }
            } catch (Exception e) {
                res.isSuccess = false;
                res.message = 'Renewal failed: ' + e.getMessage();
            }
            results.add(res);
        }
        return results;
    }
}