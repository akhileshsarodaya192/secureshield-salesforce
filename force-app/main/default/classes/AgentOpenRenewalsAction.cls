public with sharing class AgentOpenRenewalsAction {

    public class Request {
        @InvocableVariable(
            required=false
            label='Lapse Risk Band Filter'
            description='Optional filter by Lapse Risk Band: High, Medium, Low, or All (defaults to All open renewals)'
        )
        public String riskBandFilter;
    }

    public class Response {
        @InvocableVariable(label='Open Renewals Summary')
        public String summary;
    }

    @InvocableMethod(
        label='List Open Renewal Trackers'
        description='Returns all SecureShield policies that currently have an open Renewal Tracker awaiting renewal, optionally filtered by Lapse Risk Band (High, Medium, Low, or All).'
    )
    public static List<Response> getOpenRenewals(List<Request> requests) {
        List<Response> results = new List<Response>();
        for (Request req : requests) {
            String filter = (req != null && String.isNotBlank(req.riskBandFilter))
                ? req.riskBandFilter.trim()
                : 'All';

            List<Renewal_Tracker__c> openTrackers;
            if (filter.equalsIgnoreCase('High') || filter.equalsIgnoreCase('Medium') || filter.equalsIgnoreCase('Low')) {
                openTrackers = [
                    SELECT Name, Policy__r.Name, Policy__r.Policy_Number__c, Status__c,
                           Lapse_Risk_Band__c, Renewal_Premium__c, Policy__r.End_Date__c
                    FROM Renewal_Tracker__c
                    WHERE Status__c != :RenewalService.TRACKER_RENEWED
                      AND Lapse_Risk_Band__c = :filter
                    ORDER BY Policy__r.End_Date__c ASC
                    LIMIT 25
                ];
            } else {
                openTrackers = [
                    SELECT Name, Policy__r.Name, Policy__r.Policy_Number__c, Status__c,
                           Lapse_Risk_Band__c, Renewal_Premium__c, Policy__r.End_Date__c
                    FROM Renewal_Tracker__c
                    WHERE Status__c != :RenewalService.TRACKER_RENEWED
                    ORDER BY Policy__r.End_Date__c ASC
                    LIMIT 25
                ];
            }

            Response res = new Response();
            if (openTrackers.isEmpty()) {
                res.summary = 'There are currently no open Renewal Trackers'
                    + (filter.equalsIgnoreCase('All') ? '.' : ' for risk band ' + filter + '.');
            } else {
                List<String> lines = new List<String>();
                for (Renewal_Tracker__c rt : openTrackers) {
                    lines.add(rt.Policy__r.Name + ' (' + rt.Policy__r.Policy_Number__c + ') — Tracker: '
                        + rt.Name + ', Status: ' + rt.Status__c
                        + ', Risk: ' + rt.Lapse_Risk_Band__c
                        + ', Renewal Premium: INR ' + (rt.Renewal_Premium__c != null ? rt.Renewal_Premium__c.format() : 'N/A'));
                }
                res.summary = String.join(lines, '\n');
            }
            results.add(res);
        }
        return results;
    }
}