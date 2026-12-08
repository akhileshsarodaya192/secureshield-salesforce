public with sharing class ClaimController {

    public class ClaimSummary {
        @AuraEnabled public Claim__c claim;
        @AuraEnabled public Decimal recommendedAmount;
        @AuraEnabled public Boolean highFraudRisk;
    }

    private static AuraHandledException buildAuraException(Exception e) {
        AuraHandledException ex = new AuraHandledException(e.getMessage());
        ex.setMessage(e.getMessage());
        return ex;
    }

    @AuraEnabled(cacheable=true)
    public static ClaimSummary getClaimDetails(Id claimId) {
        try {
            Claim__c c = ClaimService.loadClaim(claimId);
            ClaimSummary res = new ClaimSummary();
            res.claim = c;
            res.recommendedAmount = ClaimService.calculateRecommendedAmount(c, c.Coverage__r, c.Policy__r);
            res.highFraudRisk = c.Fraud_Score__c != null && c.Fraud_Score__c >= ClaimService.HIGH_FRAUD_THRESHOLD;
            return res;
        } catch (Exception e) {
            throw buildAuraException(e);
        }
    }

    @AuraEnabled
    public static ClaimSummary adjudicate(Id claimId, String decision, Decimal approvedAmount, String notes, Boolean seniorOverride) {
        try {
            Claim__c updated = ClaimService.adjudicateClaim(claimId, decision, approvedAmount, notes, seniorOverride);
            ClaimSummary res = new ClaimSummary();
            res.claim = updated;
            res.recommendedAmount = ClaimService.calculateRecommendedAmount(updated, updated.Coverage__r, updated.Policy__r);
            res.highFraudRisk = updated.Fraud_Score__c != null && updated.Fraud_Score__c >= ClaimService.HIGH_FRAUD_THRESHOLD;
            return res;
        } catch (Exception e) {
            throw buildAuraException(e);
        }
    }

    @AuraEnabled
    public static ClaimSummary settle(Id claimId, Date settlementDate) {
        try {
            Claim__c updated = ClaimService.settleClaim(claimId, settlementDate);
            ClaimSummary res = new ClaimSummary();
            res.claim = updated;
            res.recommendedAmount = ClaimService.calculateRecommendedAmount(updated, updated.Coverage__r, updated.Policy__r);
            res.highFraudRisk = updated.Fraud_Score__c != null && updated.Fraud_Score__c >= ClaimService.HIGH_FRAUD_THRESHOLD;
            return res;
        } catch (Exception e) {
            throw buildAuraException(e);
        }
    }
}