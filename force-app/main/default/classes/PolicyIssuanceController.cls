public with sharing class PolicyIssuanceController {

    @AuraEnabled
    public static PolicyIssuanceService.IssueContext getContext(Id opportunityId) {
        return PolicyIssuanceService.getContext(opportunityId);
    }

    @AuraEnabled
    public static PolicyIssuanceService.IssueResult issuePolicy(Id opportunityId, Date startDate,
            String paymentFrequency, List<PolicyIssuanceService.MemberInput> members) {
        try {
            return PolicyIssuanceService.issue(opportunityId, startDate, paymentFrequency, members);
        } catch (PolicyIssuanceService.IssueException e) {
            AuraHandledException ex = new AuraHandledException(e.getMessage());
            ex.setMessage(e.getMessage());
            throw ex;
        }
    }
}
