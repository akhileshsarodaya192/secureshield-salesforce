@IsTest
private class SalesAgentDashboardControllerTest {

    @IsTest
    static void returnsMetricsAndActionRowsForSignedInAgent() {
        Account customer = new Account(
            Name = 'Priya Nair',
            KYC_Status__c = 'Pending'
        );
        insert customer;

        Contact primaryContact = new Contact(
            LastName = 'Nair',
            Email = 'priya.nair@example.com',
            AccountId = customer.Id
        );
        insert primaryContact;

        Lead openLead = new Lead(
            LastName = 'Karan Verma',
            Company = 'Karan Verma',
            Status = 'Open - Not Contacted'
        );
        Lead leadToConvert = new Lead(
            LastName = 'Sneha Joshi',
            Company = 'Sneha Joshi',
            Status = 'Open - Not Contacted'
        );
        insert new List<Lead>{ openLead, leadToConvert };

        String convertedStatus = [
            SELECT MasterLabel
            FROM LeadStatus
            WHERE IsConverted = true
            LIMIT 1
        ].MasterLabel;
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(leadToConvert.Id);
        lc.setConvertedStatus(convertedStatus);
        lc.setDoNotCreateOpportunity(true);
        Database.convertLead(lc);

        Opportunity openOpp = new Opportunity(
            Name = 'Priya Nair - Gold Health',
            AccountId = customer.Id,
            StageName = 'Qualification',
            CloseDate = Date.today().addDays(15),
            Amount = 18000
        );
        Opportunity wonOppWithoutPolicy = new Opportunity(
            Name = 'Priya Nair - Top-Up Health',
            AccountId = customer.Id,
            StageName = 'Closed Won',
            CloseDate = Date.today(),
            Amount = 12000
        );
        insert new List<Opportunity>{ openOpp, wonOppWithoutPolicy };

        Quote expiringQuote = new Quote(
            Name = 'Q-Expiring-Soon',
            OpportunityId = openOpp.Id,
            ExpirationDate = Date.today().addDays(3)
        );
        insert expiringQuote;

        // Insert policies in Draft first so Insured_Party__c roll-ups satisfy member count validation rules
        Policy__c activePolicy = new Policy__c(
            Account__c = customer.Id,
            Primary_Contact__c = primaryContact.Id,
            Agent__c = UserInfo.getUserId(),
            Policy_Type__c = 'Health',
            Plan_Tier__c = 'Gold',
            Cover_Type__c = 'Individual',
            Status__c = 'Draft',
            Start_Date__c = Date.today().addDays(-350),
            End_Date__c = Date.today().addDays(15),
            Sum_Insured__c = 500000,
            Annual_Premium__c = 15000
        );
        Policy__c draftPolicy = new Policy__c(
            Account__c = customer.Id,
            Primary_Contact__c = primaryContact.Id,
            Agent__c = UserInfo.getUserId(),
            Policy_Type__c = 'Health',
            Plan_Tier__c = 'Platinum',
            Cover_Type__c = 'Family Floater',
            Status__c = 'Draft',
            Start_Date__c = Date.today(),
            End_Date__c = Date.today().addDays(365),
            Sum_Insured__c = 1000000,
            Annual_Premium__c = 28000
        );
        insert new List<Policy__c>{ activePolicy, draftPolicy };

        Id memberRtId = Schema.SObjectType.Insured_Party__c
            .getRecordTypeInfosByDeveloperName().get('Member').getRecordTypeId();

        Insured_Party__c activeMember = new Insured_Party__c(
            Policy__c = activePolicy.Id,
            RecordTypeId = memberRtId,
            Member_Name__c = 'Priya Nair',
            Relationship__c = 'Self',
            Date_of_Birth__c = Date.newInstance(1990, 5, 15),
            Is_Primary_Insured__c = true,
            Status__c = 'Active'
        );
        insert new List<Insured_Party__c>{
            activeMember,
            new Insured_Party__c(
                Policy__c = draftPolicy.Id,
                RecordTypeId = memberRtId,
                Member_Name__c = 'Priya Nair',
                Relationship__c = 'Self',
                Date_of_Birth__c = Date.newInstance(1990, 5, 15),
                Is_Primary_Insured__c = true,
                Status__c = 'Active'
            ),
            new Insured_Party__c(
                Policy__c = draftPolicy.Id,
                RecordTypeId = memberRtId,
                Member_Name__c = 'Rohan Nair',
                Relationship__c = 'Spouse',
                Date_of_Birth__c = Date.newInstance(1988, 8, 20),
                Is_Primary_Insured__c = false,
                Status__c = 'Active'
            )
        };

        activePolicy.Status__c = 'Active';
        update activePolicy;

        insert new List<Premium_Payment__c>{
            new Premium_Payment__c(
                Policy__c = activePolicy.Id,
                Installment_Number__c = 2,
                Amount__c = 3750,
                Late_Fee__c = 75,
                Due_Date__c = Date.today().addDays(-10),
                Status__c = 'Overdue'
            ),
            new Premium_Payment__c(
                Policy__c = activePolicy.Id,
                Installment_Number__c = 3,
                Amount__c = 3750,
                Due_Date__c = Date.today().addDays(10),
                Status__c = 'Due'
            )
        };

        insert new Renewal_Tracker__c(
            Policy__c = activePolicy.Id,
            Tracker_Key__c = activePolicy.Id + '_' + String.valueOf(activePolicy.End_Date__c),
            Renewal_Due_Date__c = activePolicy.End_Date__c,
            Lapse_Risk_Score__c = 75,
            Renewal_Premium__c = 14250,
            Status__c = 'Reminder Sent'
        );

        insert new Claim__c(
            Policy__c = activePolicy.Id,
            Insured_Party__c = activeMember.Id,
            Claim_Type__c = 'Reimbursement',
            Incident_Date__c = Date.today().addDays(-5),
            Discharge_Date__c = Date.today().addDays(-3),
            Claimed_Amount__c = 25000,
            Status__c = 'Under Assessment'
        );

        insert new Agent_Commission__c(
            Policy__c = activePolicy.Id,
            Agent__c = UserInfo.getUserId(),
            Commission_Type__c = 'New Business',
            Premium_Basis__c = 15000,
            Commission_Rate__c = 10,
            Commission_Amount__c = 1500,
            Period_Month__c = Date.today().toStartOfMonth(),
            Status__c = 'Approved',
            Approved_Date__c = Date.today()
        );

        Test.startTest();
        SalesAgentDashboardController.DashboardData result = SalesAgentDashboardController.getDashboardData();
        Test.stopTest();

        System.assertEquals(2, result.totalLeadsCount);
        System.assertEquals(1, result.convertedLeadsCount);
        System.assertEquals(1, result.openLeadsCount);
        System.assertEquals(50.0, result.leadConversionRate);

        System.assertEquals(2, result.totalOpportunitiesCount);
        System.assertEquals(1, result.convertedOpportunitiesCount);
        System.assertEquals(1, result.notConvertedOpportunitiesCount);
        System.assertEquals(1, result.closedWonMissingPolicyCount);
        System.assertEquals(1, result.expiringQuotesCount);

        System.assertEquals(1, result.activePoliciesCount);
        System.assertEquals(500000, result.totalSumInsured);
        System.assertEquals(15000, result.averageTicketSize);
        System.assertEquals(1, result.upcoming15DayDuesCount);
        System.assertEquals(1, result.pendingKycAccountsCount);
        System.assertEquals(1, result.openClaimsCount);
    }
}