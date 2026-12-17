public with sharing class ClaimPolicyController {

    public class PolicyClaimContext {
        @AuraEnabled public Id policyId;
        @AuraEnabled public String policyName;
        @AuraEnabled public String status;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Date waitingPeriodEndDate;
        @AuraEnabled public Decimal sumInsured;
        @AuraEnabled public Decimal totalClaimed;
        @AuraEnabled public Decimal remainingSumInsured;
        @AuraEnabled public Id primaryContactId;
        @AuraEnabled public Boolean isActive;
        @AuraEnabled public Boolean isWaitingPeriodOver;
        @AuraEnabled public List<OptionItem> insuredParties;
        @AuraEnabled public List<OptionItem> coverages;
        @AuraEnabled public List<OptionItem> networkPartners;
    }

    public class OptionItem {
        @AuraEnabled public String label;
        @AuraEnabled public String value;

        public OptionItem(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    @AuraEnabled(cacheable=true)
    public static PolicyClaimContext getPolicyContext(Id policyId) {
        if (policyId == null) {
            throw new AuraHandledException('Policy ID is required.');
        }

        Policy__c p = [
            SELECT Id, Name, Status__c, Start_Date__c, End_Date__c,
                   Waiting_Period_End_Date__c, Sum_Insured__c, Total_Claimed__c,
                   Remaining_Sum_Insured__c, Primary_Contact__c
            FROM Policy__c
            WHERE Id = :policyId
            WITH USER_MODE
            LIMIT 1
        ];

        PolicyClaimContext ctx = new PolicyClaimContext();
        ctx.policyId = p.Id;
        ctx.policyName = p.Name;
        ctx.status = p.Status__c;
        ctx.startDate = p.Start_Date__c;
        ctx.endDate = p.End_Date__c;
        ctx.waitingPeriodEndDate = p.Waiting_Period_End_Date__c;
        ctx.sumInsured = p.Sum_Insured__c == null ? 0 : p.Sum_Insured__c;
        ctx.totalClaimed = p.Total_Claimed__c == null ? 0 : p.Total_Claimed__c;
        ctx.remainingSumInsured = p.Remaining_Sum_Insured__c == null ? 0 : p.Remaining_Sum_Insured__c;
        ctx.primaryContactId = p.Primary_Contact__c;
        ctx.isActive = p.Status__c == 'Active';
        ctx.isWaitingPeriodOver = p.Waiting_Period_End_Date__c == null || Date.today() >= p.Waiting_Period_End_Date__c;

        ctx.insuredParties = new List<OptionItem>();
        for (Insured_Party__c m : [
            SELECT Id, Name, Member_Name__c, Relationship__c
            FROM Insured_Party__c
            WHERE Policy__c = :policyId AND Status__c = 'Active'
            WITH USER_MODE
            ORDER BY Is_Primary_Insured__c DESC, Name ASC
        ]) {
            String displayName = String.isNotBlank(m.Member_Name__c) ? m.Member_Name__c : m.Name;
            if (String.isNotBlank(m.Relationship__c)) {
                displayName += ' (' + m.Relationship__c + ')';
            }
            ctx.insuredParties.add(new OptionItem(displayName, m.Id));
        }

        ctx.coverages = new List<OptionItem>();
        for (Coverage__c c : [
            SELECT Id, Name, Coverage_Type__c, Coverage_Amount__c
            FROM Coverage__c
            WHERE Policy__c = :policyId AND Is_Active__c = true
            WITH USER_MODE
            ORDER BY Coverage_Type__c ASC
        ]) {
            String label = String.isNotBlank(c.Coverage_Type__c) ? c.Coverage_Type__c : c.Name;
            if (c.Coverage_Amount__c != null) {
                label += ' (Limit: ₹' + c.Coverage_Amount__c.setScale(0).format() + ')';
            }
            ctx.coverages.add(new OptionItem(label, c.Id));
        }

        ctx.networkPartners = new List<OptionItem>();
        for (Account a : [
            SELECT Id, Name
            FROM Account
            WHERE RecordType.DeveloperName = 'Partner'
            WITH USER_MODE
            ORDER BY Name ASC
            LIMIT 200
        ]) {
            ctx.networkPartners.add(new OptionItem(a.Name, a.Id));
        }

        return ctx;
    }

    @AuraEnabled
    public static Claim__c submitClaim(
        Id policyId,
        Id insuredPartyId,
        Id coverageId,
        Id partnerId,
        String claimType,
        Date incidentDate,
        Date dischargeDate,
        Decimal claimedAmount,
        Decimal preAuthAmount,
        String diagnosis
    ) {
        if (policyId == null) {
            throw new AuraHandledException('Policy ID is missing.');
        }
        if (claimedAmount == null || claimedAmount <= 0) {
            throw new AuraHandledException('Claimed amount must be greater than zero.');
        }
        if (incidentDate == null) {
            throw new AuraHandledException('Admission / Incident Date is required.');
        }

        Policy__c p = [
            SELECT Id, Primary_Contact__c
            FROM Policy__c
            WHERE Id = :policyId
            WITH USER_MODE
            LIMIT 1
        ];

        Claim__c claim = new Claim__c(
            Policy__c = policyId,
            Claimant__c = p.Primary_Contact__c,
            Insured_Party__c = insuredPartyId,
            Coverage__c = coverageId,
            Partner__c = partnerId,
            Claim_Type__c = claimType,
            Incident_Date__c = incidentDate,
            Discharge_Date__c = dischargeDate,
            Claimed_Amount__c = claimedAmount.setScale(2),
            Pre_Auth_Amount__c = (claimType == 'Cashless' && preAuthAmount != null) ? preAuthAmount.setScale(2) : null,
            Pre_Auth_Status__c = claimType == 'Cashless' ? 'Pending' : null,
            Diagnosis__c = diagnosis,
            Status__c = 'Submitted'
        );

        try {
            insert as user claim;
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        }

        return [
            SELECT Id, Name, Status__c
            FROM Claim__c
            WHERE Id = :claim.Id
            WITH USER_MODE
            LIMIT 1
        ];
    }
}