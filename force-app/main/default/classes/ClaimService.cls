// without sharing: policy claim rollups (Claims_Count__c, Total_Claimed__c) are system-calculated
// and must update even when the adjuster lacks direct edit rights on Policy__c.
public without sharing class ClaimService {

    public class ClaimException extends Exception {}

    public static final String STATUS_SUBMITTED = 'Submitted';
    public static final String STATUS_UNDER_ASSESSMENT = 'Under Assessment';
    public static final String STATUS_QUERY_RAISED = 'Query Raised';
    public static final String STATUS_APPROVED = 'Approved';
    public static final String STATUS_REJECTED = 'Rejected';
    public static final String STATUS_PAID = 'Paid';
    public static final String STATUS_CLOSED = 'Closed';

    public static final Decimal HIGH_FRAUD_THRESHOLD = 70;

    private static final Set<String> PAYOUT_STATUSES = new Set<String>{ STATUS_APPROVED, STATUS_PAID };

    // Validates policy status, coverage period, and waiting period on new claims
    public static void validateNewClaims(List<Claim__c> claims) {
        Set<Id> policyIds = new Set<Id>();
        for (Claim__c c : claims) {
            if (c.Policy__c != null) {
                policyIds.add(c.Policy__c);
            }
        }
        if (policyIds.isEmpty()) {
            return;
        }

        Map<Id, Policy__c> policies = new Map<Id, Policy__c>([
            SELECT Id, Status__c, Start_Date__c, End_Date__c, Waiting_Period_End_Date__c, Remaining_Sum_Insured__c
            FROM Policy__c
            WHERE Id IN :policyIds
        ]);

        for (Claim__c c : claims) {
            if (String.isBlank(c.Status__c)) {
                c.Status__c = STATUS_SUBMITTED;
            }
            Policy__c p = policies.get(c.Policy__c);
            if (p == null) {
                continue;
            }
            if (p.Status__c != PolicyService.STATUS_ACTIVE) {
                c.Policy__c.addError('Claims can only be filed against an Active policy.');
                continue;
            }
            if (c.Incident_Date__c != null) {
                if ((p.Start_Date__c != null && c.Incident_Date__c < p.Start_Date__c)
                        || (p.End_Date__c != null && c.Incident_Date__c > p.End_Date__c)) {
                    c.Incident_Date__c.addError('Incident date must fall within the active policy coverage period.');
                } else if (p.Waiting_Period_End_Date__c != null && c.Incident_Date__c < p.Waiting_Period_End_Date__c) {
                    c.Incident_Date__c.addError('Incident occurred during the policy waiting period (ends '
                        + String.valueOf(p.Waiting_Period_End_Date__c) + ').');
                }
            }
        }
    }

    // Computes recommended payable amount after deductible, co-pay, coverage limit & remaining sum insured
    public static Decimal calculateRecommendedAmount(Claim__c claim, Coverage__c coverage, Policy__c policy) {
        Decimal claimed = claim.Claimed_Amount__c == null ? 0 : claim.Claimed_Amount__c;
        if (claimed <= 0) {
            return 0;
        }
        Decimal deductible = (coverage != null && coverage.Deductible__c != null) ? coverage.Deductible__c : 0;
        Decimal coPayPercent = (coverage != null && coverage.Co_Pay_Percent__c != null) ? coverage.Co_Pay_Percent__c : 0;

        Decimal afterDeductible = Math.max(0, claimed - deductible);
        Decimal afterCoPay = (afterDeductible * (100 - coPayPercent) / 100).setScale(2);

        if (coverage != null && coverage.Coverage_Amount__c != null && afterCoPay > coverage.Coverage_Amount__c) {
            afterCoPay = coverage.Coverage_Amount__c;
        }
        if (policy != null && policy.Remaining_Sum_Insured__c != null && afterCoPay > policy.Remaining_Sum_Insured__c) {
            afterCoPay = policy.Remaining_Sum_Insured__c;
        }
        return afterCoPay.setScale(2);
    }

    // Adjudicates a claim: Approve, Reject, or Raise Query
    public static Claim__c adjudicateClaim(Id claimId, String decision, Decimal approvedAmount, String notes, Boolean seniorOverride) {
        Claim__c claim = loadClaim(claimId);

        if (claim.Status__c == STATUS_PAID || claim.Status__c == STATUS_CLOSED) {
            throw new ClaimException('A ' + claim.Status__c + ' claim cannot be re-adjudicated.');
        }

        if (decision == STATUS_APPROVED) {
            if (claim.Fraud_Score__c != null && claim.Fraud_Score__c >= HIGH_FRAUD_THRESHOLD && seniorOverride != true) {
                throw new ClaimException('High fraud score (' + claim.Fraud_Score__c
                    + ') requires Senior Adjuster override before approval.');
            }
            if (claim.Claim_Type__c == 'Cashless' && claim.Pre_Auth_Status__c != 'Approved') {
                throw new ClaimException('Cashless claims require an Approved pre-authorization before claim approval.');
            }
            Decimal amount = approvedAmount != null
                ? approvedAmount.setScale(2)
                : calculateRecommendedAmount(claim, claim.Coverage__r, claim.Policy__r);
            if (amount <= 0) {
                throw new ClaimException('Approved amount must be greater than zero.');
            }
            if (claim.Policy__r.Remaining_Sum_Insured__c != null && amount > claim.Policy__r.Remaining_Sum_Insured__c) {
                throw new ClaimException('Approved amount exceeds remaining sum insured ('
                    + claim.Policy__r.Remaining_Sum_Insured__c + ').');
            }
            claim.Status__c = STATUS_APPROVED;
            claim.Approved_Amount__c = amount;
            claim.Rejection_Reason__c = null;
        } else if (decision == STATUS_REJECTED) {
            if (claim.Status__c == STATUS_APPROVED) {
                throw new ClaimException('An Approved claim cannot be rejected directly.');
            }
            if (String.isBlank(notes)) {
                throw new ClaimException('Please select a rejection reason.');
            }
            claim.Status__c = STATUS_REJECTED;
            claim.Approved_Amount__c = 0;
            claim.Rejection_Reason__c = notes;
        } else if (decision == STATUS_QUERY_RAISED || decision == STATUS_UNDER_ASSESSMENT) {
            claim.Status__c = decision;
        } else {
            throw new ClaimException('Unsupported adjudication status: ' + decision);
        }

        try {
            update claim;
        } catch (DmlException e) {
            throw new ClaimException(e.getDmlMessage(0));
        }
        return loadClaim(claimId);
    }

    // Settles an Approved claim and stamps Settlement_Date__c
    public static Claim__c settleClaim(Id claimId, Date settlementDate) {
        Claim__c claim = loadClaim(claimId);
        if (claim.Status__c != STATUS_APPROVED) {
            throw new ClaimException('Only Approved claims can be settled and marked Paid.');
        }
        claim.Status__c = STATUS_PAID;
        claim.Settlement_Date__c = settlementDate == null ? Date.today() : settlementDate;
        try {
            update claim;
        } catch (DmlException e) {
            throw new ClaimException(e.getDmlMessage(0));
        }
        return loadClaim(claimId);
    }

    public static Set<Id> collectPolicyIds(List<Claim__c> claims, Map<Id, Claim__c> oldMap) {
        Set<Id> policyIds = new Set<Id>();
        for (Claim__c c : claims) {
            Claim__c old = oldMap == null ? null : oldMap.get(c.Id);
            Boolean relevant = old == null
                || c.Status__c != old.Status__c
                || c.Approved_Amount__c != old.Approved_Amount__c
                || c.Policy__c != old.Policy__c;
            if (!relevant) {
                continue;
            }
            if (c.Policy__c != null) {
                policyIds.add(c.Policy__c);
            }
            if (old != null && old.Policy__c != null) {
                policyIds.add(old.Policy__c);
            }
        }
        return policyIds;
    }

    // Updates Policy__c.Claims_Count__c and Policy__c.Total_Claimed__c (which drives Remaining_Sum_Insured__c)
    public static void recalculatePolicyClaimTotals(Set<Id> policyIds) {
        if (policyIds == null || policyIds.isEmpty()) {
            return;
        }
        Map<Id, Policy__c> toUpdate = new Map<Id, Policy__c>();
        for (Id policyId : policyIds) {
            toUpdate.put(policyId, new Policy__c(
                Id = policyId,
                Claims_Count__c = 0,
                Total_Claimed__c = 0
            ));
        }

        for (AggregateResult ar : [
            SELECT Policy__c pol, COUNT(Id) cnt
            FROM Claim__c
            WHERE Policy__c IN :policyIds
              AND Status__c != :STATUS_REJECTED
            GROUP BY Policy__c
        ]) {
            Policy__c p = toUpdate.get((Id) ar.get('pol'));
            p.Claims_Count__c = (Integer) ar.get('cnt');
        }

        for (AggregateResult ar : [
            SELECT Policy__c pol, SUM(Approved_Amount__c) total
            FROM Claim__c
            WHERE Policy__c IN :policyIds
              AND Status__c IN :PAYOUT_STATUSES
            GROUP BY Policy__c
        ]) {
            Policy__c p = toUpdate.get((Id) ar.get('pol'));
            Decimal sumApproved = (Decimal) ar.get('total');
            p.Total_Claimed__c = sumApproved == null ? 0 : sumApproved;
        }

        update toUpdate.values();
    }

    public static Claim__c loadClaim(Id claimId) {
        List<Claim__c> rows = claimId == null ? new List<Claim__c>() : [
            SELECT Id, Name, Status__c, Claim_Type__c, Incident_Date__c, Discharge_Date__c,
                   Claimed_Amount__c, Approved_Amount__c, Pre_Auth_Amount__c, Pre_Auth_Status__c,
                   Fraud_Score__c, Diagnosis__c, Rejection_Reason__c, Settlement_Date__c,
                   Policy__c, Policy__r.Name, Policy__r.Policy_Number__c, Policy__r.Status__c,
                   Policy__r.Sum_Insured__c, Policy__r.Total_Claimed__c, Policy__r.Remaining_Sum_Insured__c,
                   Coverage__c, Coverage__r.Coverage_Type__c, Coverage__r.Coverage_Amount__c,
                   Coverage__r.Deductible__c, Coverage__r.Co_Pay_Percent__c,
                   Insured_Party__c, Insured_Party__r.Member_Name__c,
                   Partner__c, Partner__r.Name
            FROM Claim__c
            WHERE Id = :claimId
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new ClaimException('Claim record not found.');
        }
        return rows[0];
    }
}