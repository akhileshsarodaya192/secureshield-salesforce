public with sharing class SalesAgentDashboardController {

    public class DashboardData {
        // Leads & Pipeline Funnel
        @AuraEnabled public Integer totalLeadsCount = 0;
        @AuraEnabled public Integer convertedLeadsCount = 0;
        @AuraEnabled public Integer openLeadsCount = 0;
        @AuraEnabled public Decimal leadConversionRate = 0;

        @AuraEnabled public Integer totalOpportunitiesCount = 0;
        @AuraEnabled public Integer convertedOpportunitiesCount = 0;
        @AuraEnabled public Integer notConvertedOpportunitiesCount = 0;
        @AuraEnabled public Integer openOpportunitiesCount = 0;
        @AuraEnabled public Integer closedLostOpportunitiesCount = 0;
        @AuraEnabled public Decimal openPipelineAmount = 0;
        @AuraEnabled public Integer draftPoliciesCount = 0;
        @AuraEnabled public Decimal draftPoliciesPremium = 0;
        @AuraEnabled public Decimal conversionRate = 0;

        // Deal Velocity & Quote Health (Addition 1)
        @AuraEnabled public Integer closedWonMissingPolicyCount = 0;
        @AuraEnabled public Decimal closedWonMissingPolicyAmount = 0;
        @AuraEnabled public Integer expiringQuotesCount = 0;

        // Active Portfolio & Valuation (Addition 3)
        @AuraEnabled public Integer activePoliciesCount = 0;
        @AuraEnabled public Integer newBusinessPoliciesCount = 0;
        @AuraEnabled public Integer renewalPoliciesCount = 0;
        @AuraEnabled public Decimal totalActivePremium = 0;
        @AuraEnabled public Decimal totalSumInsured = 0;
        @AuraEnabled public Decimal averageTicketSize = 0;
        @AuraEnabled public Integer totalCoveredLives = 0;
        @AuraEnabled public Integer basicTierCount = 0;
        @AuraEnabled public Integer goldTierCount = 0;
        @AuraEnabled public Integer platinumTierCount = 0;
        @AuraEnabled public Integer individualCoverCount = 0;
        @AuraEnabled public Integer floaterCoverCount = 0;

        // Commissions
        @AuraEnabled public Decimal earnedMtd = 0;
        @AuraEnabled public Decimal earnedYtd = 0;
        @AuraEnabled public Decimal accruedAmount = 0;
        @AuraEnabled public Decimal approvedAmount = 0;
        @AuraEnabled public Decimal paidAmount = 0;
        @AuraEnabled public Decimal clawedBackAmount = 0;
        @AuraEnabled public Decimal newBusinessCommission = 0;
        @AuraEnabled public Decimal renewalCommission = 0;

        // Retention, Collections & KYC Readiness (Additions 2 & 3)
        @AuraEnabled public Integer openRenewalsCount = 0;
        @AuraEnabled public Decimal renewalPremiumAtStake = 0;
        @AuraEnabled public Integer highRiskRenewalsCount = 0;
        @AuraEnabled public Integer urgent7DayRenewalsCount = 0;
        @AuraEnabled public Integer overduePaymentsCount = 0;
        @AuraEnabled public Decimal overduePaymentsAmount = 0;
        @AuraEnabled public Integer upcoming15DayDuesCount = 0;
        @AuraEnabled public Decimal upcoming15DayDuesAmount = 0;
        @AuraEnabled public Integer pendingKycAccountsCount = 0;
        @AuraEnabled public Integer openClaimsCount = 0;
        @AuraEnabled public Decimal openClaimsAmount = 0;
        @AuraEnabled public Decimal persistencyRate = 100;

        // Action Queues
        @AuraEnabled public List<ActionRow> draftPolicies = new List<ActionRow>();
        @AuraEnabled public List<ActionRow> dealsNeedingPolicy = new List<ActionRow>();
        @AuraEnabled public List<ActionRow> urgentRenewals = new List<ActionRow>();
        @AuraEnabled public List<ActionRow> overdueInstallments = new List<ActionRow>();
        @AuraEnabled public List<ActionRow> pendingKycAccounts = new List<ActionRow>();
        @AuraEnabled public List<ActionRow> openClaims = new List<ActionRow>();
        @AuraEnabled public List<ActionRow> recentCommissions = new List<ActionRow>();
    }

    public class ActionRow {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String name;
        @AuraEnabled public String subtitle;
        @AuraEnabled public String badgeLabel;
        @AuraEnabled public String badgeClass;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Date targetDate;
    }

    @AuraEnabled(cacheable=true)
    public static DashboardData getDashboardData() {
        Id agentId = UserInfo.getUserId();
        DashboardData data = new DashboardData();
        Date today = Date.today();
        Date monthStart = today.toStartOfMonth();
        Date yearStart = Date.newInstance(today.year(), 1, 1);
        Date next7Days = today.addDays(7);
        Date next15Days = today.addDays(15);

        // 1. Leads (Total Generated, Converted, Open)
        for (Lead ld : [
            SELECT Id, IsConverted
            FROM Lead
            WHERE OwnerId = :agentId
        ]) {
            data.totalLeadsCount++;
            if (ld.IsConverted) {
                data.convertedLeadsCount++;
            } else {
                data.openLeadsCount++;
            }
        }
        data.leadConversionRate = data.totalLeadsCount > 0
            ? ((Decimal.valueOf(data.convertedLeadsCount) / Decimal.valueOf(data.totalLeadsCount)) * 100).setScale(1)
            : 0;

        // 2. Opportunities & Closed-Won Deals Missing Policies
        Map<Id, Opportunity> wonOppMap = new Map<Id, Opportunity>();
        Set<Id> allAgentOppIds = new Set<Id>();

        for (Opportunity opp : [
            SELECT Id, Name, Account.Name, StageName, Amount, CloseDate, IsClosed, IsWon
            FROM Opportunity
            WHERE OwnerId = :agentId
            ORDER BY CloseDate ASC
        ]) {
            allAgentOppIds.add(opp.Id);
            data.totalOpportunitiesCount++;
            if (opp.IsWon) {
                data.convertedOpportunitiesCount++;
                wonOppMap.put(opp.Id, opp);
            } else {
                data.notConvertedOpportunitiesCount++;
                if (!opp.IsClosed) {
                    data.openOpportunitiesCount++;
                    data.openPipelineAmount += (opp.Amount != null ? opp.Amount : 0);
                } else {
                    data.closedLostOpportunitiesCount++;
                }
            }
        }
        data.conversionRate = data.totalOpportunitiesCount > 0
            ? ((Decimal.valueOf(data.convertedOpportunitiesCount) / Decimal.valueOf(data.totalOpportunitiesCount)) * 100).setScale(1)
            : 0;

        // 2b. Expiring Quotes (Next 7 Days) on Agent's Open Opportunities
        if (!allAgentOppIds.isEmpty()) {
            data.expiringQuotesCount = [
                SELECT COUNT()
                FROM Quote
                WHERE OpportunityId IN :allAgentOppIds
                  AND Opportunity.IsClosed = false
                  AND ExpirationDate >= :today
                  AND ExpirationDate <= :next7Days
            ];
        }

        // 3. Policies Owned by Agent
        Integer lapsedOrCancelled = 0;
        Set<Id> agentPolicyIds = new Set<Id>();
        Set<Id> issuedOppIds = new Set<Id>();
        Set<Id> policyholderAccountIds = new Set<Id>();

        for (Policy__c pol : [
            SELECT Id, Name, Account__c, Account__r.Name, Opportunity__c, Status__c,
                   Plan_Tier__c, Cover_Type__c, Annual_Premium__c, Sum_Insured__c,
                   Members_Count__c, Start_Date__c, Renewal_Of__c
            FROM Policy__c
            WHERE Agent__c = :agentId
            ORDER BY CreatedDate DESC
        ]) {
            agentPolicyIds.add(pol.Id);
            if (pol.Opportunity__c != null) {
                issuedOppIds.add(pol.Opportunity__c);
            }
            if (pol.Account__c != null) {
                policyholderAccountIds.add(pol.Account__c);
            }

            Decimal prem = pol.Annual_Premium__c != null ? pol.Annual_Premium__c : 0;
            Decimal sumIns = pol.Sum_Insured__c != null ? pol.Sum_Insured__c : 0;

            if (pol.Status__c == 'Draft') {
                data.draftPoliciesCount++;
                data.draftPoliciesPremium += prem;
                if (data.draftPolicies.size() < 5) {
                    ActionRow row = new ActionRow();
                    row.recordId = pol.Id;
                    row.name = pol.Name;
                    row.subtitle = (pol.Account__r != null ? pol.Account__r.Name : 'Customer')
                        + ' • ' + pol.Plan_Tier__c + ' (' + pol.Cover_Type__c + ')';
                    row.badgeLabel = 'Draft';
                    row.badgeClass = 'slds-badge slds-theme_warning';
                    row.amount = prem;
                    row.targetDate = pol.Start_Date__c;
                    data.draftPolicies.add(row);
                }
            } else if (pol.Status__c == 'Active') {
                data.activePoliciesCount++;
                data.totalActivePremium += prem;
                data.totalSumInsured += sumIns;
                data.totalCoveredLives += (pol.Members_Count__c != null ? Integer.valueOf(pol.Members_Count__c) : 0);

                if (pol.Renewal_Of__c == null) {
                    data.newBusinessPoliciesCount++;
                } else {
                    data.renewalPoliciesCount++;
                }

                if (pol.Plan_Tier__c == 'Basic') data.basicTierCount++;
                else if (pol.Plan_Tier__c == 'Gold') data.goldTierCount++;
                else if (pol.Plan_Tier__c == 'Platinum') data.platinumTierCount++;

                if (pol.Cover_Type__c == 'Individual') data.individualCoverCount++;
                else if (pol.Cover_Type__c == 'Family Floater') data.floaterCoverCount++;
            } else if (pol.Status__c == 'Lapsed' || pol.Status__c == 'Cancelled') {
                lapsedOrCancelled++;
            }
        }

        // Calculate Average Ticket Size & Persistency Rate
        data.averageTicketSize = data.activePoliciesCount > 0
            ? (data.totalActivePremium / Decimal.valueOf(data.activePoliciesCount)).setScale(0)
            : 0;

        Integer persistencyDenominator = data.activePoliciesCount + lapsedOrCancelled;
        data.persistencyRate = persistencyDenominator > 0
            ? ((Decimal.valueOf(data.activePoliciesCount) / Decimal.valueOf(persistencyDenominator)) * 100).setScale(1)
            : 100;

        // Identify Closed-Won Opportunities still missing a Policy__c
        for (Opportunity wonOpp : wonOppMap.values()) {
            if (!issuedOppIds.contains(wonOpp.Id)) {
                Decimal amt = wonOpp.Amount != null ? wonOpp.Amount : 0;
                data.closedWonMissingPolicyCount++;
                data.closedWonMissingPolicyAmount += amt;
                if (data.dealsNeedingPolicy.size() < 5) {
                    ActionRow row = new ActionRow();
                    row.recordId = wonOpp.Id;
                    row.name = wonOpp.Name;
                    row.subtitle = (wonOpp.Account != null ? wonOpp.Account.Name : 'Customer')
                        + ' • Closed Won (' + String.valueOf(wonOpp.CloseDate) + ')';
                    row.badgeLabel = 'Issue Policy';
                    row.badgeClass = 'slds-badge slds-theme_warning';
                    row.amount = amt;
                    row.targetDate = wonOpp.CloseDate;
                    data.dealsNeedingPolicy.add(row);
                }
            }
        }

        // 3b. Policyholder Accounts Pending KYC Verification
        for (Account acc : [
            SELECT Id, Name, KYC_Status__c, Customer_Segment__c, Total_Active_Premium__c
            FROM Account
            WHERE (OwnerId = :agentId OR Id IN :policyholderAccountIds)
              AND RecordType.DeveloperName != 'Partner'
              AND KYC_Status__c != 'Verified'
            ORDER BY CreatedDate DESC
        ]) {
            data.pendingKycAccountsCount++;
            if (data.pendingKycAccounts.size() < 5) {
                ActionRow row = new ActionRow();
                row.recordId = acc.Id;
                row.name = acc.Name;
                row.subtitle = (String.isNotBlank(acc.Customer_Segment__c) ? acc.Customer_Segment__c + ' • ' : '')
                    + 'KYC: ' + (String.isNotBlank(acc.KYC_Status__c) ? acc.KYC_Status__c : 'Pending');
                row.badgeLabel = String.isNotBlank(acc.KYC_Status__c) ? acc.KYC_Status__c : 'Pending KYC';
                row.badgeClass = acc.KYC_Status__c == 'Rejected'
                    ? 'slds-badge slds-theme_error'
                    : 'slds-badge slds-theme_warning';
                row.amount = acc.Total_Active_Premium__c != null ? acc.Total_Active_Premium__c : 0;
                data.pendingKycAccounts.add(row);
            }
        }

        // 4. Commissions
        for (Agent_Commission__c com : [
            SELECT Id, Name, Policy__r.Name, Commission_Type__c, Commission_Amount__c,
                   Status__c, Period_Month__c, Paid_Date__c
            FROM Agent_Commission__c
            WHERE Agent__c = :agentId
            ORDER BY CreatedDate DESC
        ]) {
            Decimal amt = com.Commission_Amount__c != null ? com.Commission_Amount__c : 0;

            if (com.Status__c == 'Accrued') {
                data.accruedAmount += amt;
            } else if (com.Status__c == 'Approved') {
                data.approvedAmount += amt;
            } else if (com.Status__c == 'Paid') {
                data.paidAmount += amt;
            } else if (com.Status__c == 'Clawed Back') {
                data.clawedBackAmount += amt;
            }

            if (com.Status__c == 'Approved' || com.Status__c == 'Paid') {
                if (com.Period_Month__c != null && com.Period_Month__c >= monthStart) {
                    data.earnedMtd += amt;
                }
                if (com.Period_Month__c != null && com.Period_Month__c >= yearStart) {
                    data.earnedYtd += amt;
                }
                if (com.Commission_Type__c == 'New Business') {
                    data.newBusinessCommission += amt;
                } else if (com.Commission_Type__c == 'Renewal') {
                    data.renewalCommission += amt;
                }
            }

            if (data.recentCommissions.size() < 5) {
                ActionRow row = new ActionRow();
                row.recordId = com.Id;
                row.name = com.Name;
                row.subtitle = (com.Policy__r != null ? com.Policy__r.Name : '') + ' • ' + com.Commission_Type__c;
                row.badgeLabel = com.Status__c;
                row.badgeClass = getCommissionBadgeClass(com.Status__c);
                row.amount = amt;
                row.targetDate = com.Period_Month__c;
                data.recentCommissions.add(row);
            }
        }

        // 5. Open Renewal Trackers, Overdue/Upcoming Payments & Open Policyholder Claims
        if (!agentPolicyIds.isEmpty()) {
            for (Renewal_Tracker__c rt : [
                SELECT Id, Name, Policy__r.Name, Policy__r.Account__r.Name,
                       Days_To_Renewal__c, Lapse_Risk_Band__c, Renewal_Premium__c, Renewal_Due_Date__c
                FROM Renewal_Tracker__c
                WHERE Policy__c IN :agentPolicyIds
                  AND Status__c != 'Renewed'
                ORDER BY Days_To_Renewal__c ASC
            ]) {
                data.openRenewalsCount++;
                data.renewalPremiumAtStake += (rt.Renewal_Premium__c != null ? rt.Renewal_Premium__c : 0);
                if (rt.Lapse_Risk_Band__c == 'High') {
                    data.highRiskRenewalsCount++;
                }
                if (rt.Days_To_Renewal__c != null && rt.Days_To_Renewal__c <= 7) {
                    data.urgent7DayRenewalsCount++;
                }

                if (data.urgentRenewals.size() < 5) {
                    ActionRow row = new ActionRow();
                    row.recordId = rt.Id;
                    row.name = rt.Name + ' (' + rt.Policy__r.Name + ')';
                    row.subtitle = (rt.Policy__r.Account__r != null ? rt.Policy__r.Account__r.Name : '')
                        + ' • ' + (rt.Days_To_Renewal__c != null ? String.valueOf(Integer.valueOf(rt.Days_To_Renewal__c)) + ' days left' : '');
                    row.badgeLabel = (rt.Lapse_Risk_Band__c != null ? rt.Lapse_Risk_Band__c : 'Low') + ' Risk';
                    row.badgeClass = rt.Lapse_Risk_Band__c == 'High'
                        ? 'slds-badge slds-theme_error'
                        : 'slds-badge slds-theme_warning';
                    row.amount = rt.Renewal_Premium__c;
                    row.targetDate = rt.Renewal_Due_Date__c;
                    data.urgentRenewals.add(row);
                }
            }

            for (Premium_Payment__c pay : [
                SELECT Id, Name, Policy__r.Name, Status__c, Amount__c, Late_Fee__c, Due_Date__c, Days_Overdue__c
                FROM Premium_Payment__c
                WHERE Policy__c IN :agentPolicyIds
                  AND (Status__c = 'Overdue'
                       OR (Status__c = 'Due' AND Due_Date__c >= :today AND Due_Date__c <= :next15Days))
                ORDER BY Due_Date__c ASC
            ]) {
                Decimal baseAmt = pay.Amount__c != null ? pay.Amount__c : 0;
                if (pay.Status__c == 'Overdue') {
                    Decimal totalDue = baseAmt + (pay.Late_Fee__c != null ? pay.Late_Fee__c : 0);
                    data.overduePaymentsCount++;
                    data.overduePaymentsAmount += totalDue;

                    if (data.overdueInstallments.size() < 5) {
                        ActionRow row = new ActionRow();
                        row.recordId = pay.Id;
                        row.name = pay.Name + ' (' + pay.Policy__r.Name + ')';
                        row.subtitle = (pay.Days_Overdue__c != null ? String.valueOf(Integer.valueOf(pay.Days_Overdue__c)) + ' days overdue' : 'Overdue');
                        row.badgeLabel = 'Overdue';
                        row.badgeClass = 'slds-badge slds-theme_error';
                        row.amount = totalDue;
                        row.targetDate = pay.Due_Date__c;
                        data.overdueInstallments.add(row);
                    }
                } else if (pay.Status__c == 'Due') {
                    data.upcoming15DayDuesCount++;
                    data.upcoming15DayDuesAmount += baseAmt;
                }
            }

            // Open Claims on Agent's Policies
            for (Claim__c clm : [
                SELECT Id, Name, Policy__r.Name, Policy__r.Account__r.Name, Claim_Type__c,
                       Status__c, Claimed_Amount__c, Incident_Date__c
                FROM Claim__c
                WHERE Policy__c IN :agentPolicyIds
                  AND Status__c IN ('Submitted', 'Under Assessment', 'Query Raised', 'Approved')
                ORDER BY CreatedDate DESC
            ]) {
                Decimal claimed = clm.Claimed_Amount__c != null ? clm.Claimed_Amount__c : 0;
                data.openClaimsCount++;
                data.openClaimsAmount += claimed;

                if (data.openClaims.size() < 5) {
                    ActionRow row = new ActionRow();
                    row.recordId = clm.Id;
                    row.name = clm.Name + ' (' + clm.Policy__r.Name + ')';
                    row.subtitle = (clm.Policy__r.Account__r != null ? clm.Policy__r.Account__r.Name : '')
                        + ' • ' + clm.Claim_Type__c;
                    row.badgeLabel = clm.Status__c;
                    row.badgeClass = clm.Status__c == 'Query Raised'
                        ? 'slds-badge slds-theme_error'
                        : 'slds-badge slds-theme_warning';
                    row.amount = claimed;
                    row.targetDate = clm.Incident_Date__c;
                    data.openClaims.add(row);
                }
            }
        }

        return data;
    }

    private static String getCommissionBadgeClass(String status) {
        if (status == 'Paid' || status == 'Approved') return 'slds-badge slds-theme_success';
        if (status == 'Clawed Back') return 'slds-badge slds-theme_error';
        return 'slds-badge slds-theme_warning';
    }
}