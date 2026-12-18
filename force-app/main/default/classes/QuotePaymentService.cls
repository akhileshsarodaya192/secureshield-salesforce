public without sharing class QuotePaymentService {

    public static Id completeFirstPayment(Id quoteId, String paymentMethod, String transactionRef) {
        Quote q = [
            SELECT Id, QuoteNumber, OpportunityId, GrandTotal, Plan_Tier__c,
                   Cover_Type__c, Sum_Insured__c, Eldest_Age__c,
                   ContactId, Contact.Name, Contact.FirstName, Contact.Email, Contact.Birthdate
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];

        // 1. Mark Quote Accepted & flag Payment Completed (cancels Scheduled Reminder Paths)
        Database.update(
            new Quote(
                Id = q.Id,
                Status = 'Accepted',
                Payment_Completed__c = true
            ),
            AccessLevel.SYSTEM_MODE
        );

        // 2. Convert Opportunity to Closed Won (passes Quote_Required_For_Closed_Won because SyncedQuoteId is set)
        Database.update(
            new Opportunity(
            Id = q.OpportunityId,
            StageName = 'Closed Won',
            CloseDate = Date.today()
            ),
            AccessLevel.SYSTEM_MODE
        );

        // 3. Build default primary MemberInput to satisfy PolicyIssuanceService.issue(...)
        PolicyIssuanceService.MemberInput primaryMember = new PolicyIssuanceService.MemberInput();
        primaryMember.memberName = String.isNotBlank(q.Contact?.Name) ? q.Contact.Name : 'Primary Insured';
        primaryMember.relationship = 'Self';
        primaryMember.isPrimary = true;
        if (q.Contact?.Birthdate != null) {
            primaryMember.dateOfBirth = q.Contact.Birthdate;
        } else if (q.Eldest_Age__c != null) {
            primaryMember.dateOfBirth = Date.today().addYears(-q.Eldest_Age__c.intValue());
        } else {
            primaryMember.dateOfBirth = Date.today().addYears(-30);
        }

        PolicyIssuanceService.IssueResult issueResult = PolicyIssuanceService.issue(
            q.OpportunityId,
            Date.today(),
            'Annual',
            new List<PolicyIssuanceService.MemberInput>{ primaryMember }
        );
        Id policyId = issueResult.policyId;

        // 4. Mark 1st Premium_Payment__c installment as Paid (uses Transaction_ID__c)
        List<Premium_Payment__c> firstInstallment = [
            SELECT Id, Status__c, Paid_Date__c, Payment_Method__c, Transaction_ID__c
            FROM Premium_Payment__c
            WHERE Policy__c = :policyId AND Installment_Number__c = 1
            LIMIT 1
        ];
        if (!firstInstallment.isEmpty()) {
            firstInstallment[0].Status__c = 'Paid';
            firstInstallment[0].Paid_Date__c = Date.today();
            firstInstallment[0].Payment_Method__c = String.isBlank(paymentMethod) ? 'UPI' : paymentMethod;
            firstInstallment[0].Transaction_ID__c = transactionRef;
            Database.update(firstInstallment[0], AccessLevel.SYSTEM_MODE);
        }

        // 5. Send Welcome Email with Policy Details
        Policy__c pol = [
            SELECT Id, Name, Policy_Number__c, Plan_Tier__c, Cover_Type__c,
                   Sum_Insured__c, Annual_Premium__c, Start_Date__c, End_Date__c, Waiting_Period_End_Date__c
            FROM Policy__c
            WHERE Id = :policyId
            LIMIT 1
        ];
        if (String.isNotBlank(q.Contact?.Email)) {
            Messaging.SingleEmailMessage welcome = new Messaging.SingleEmailMessage();
            welcome.setToAddresses(new List<String>{ q.Contact.Email });
            welcome.setSubject('Welcome to SecureShield! Your Policy ' + pol.Name + ' Is Active');
            welcome.setHtmlBody(
                '<h2>Welcome to SecureShield, ' + (String.isNotBlank(q.Contact.FirstName) ? q.Contact.FirstName : 'Valued Customer') + '!</h2>'
                + '<p>We received your first premium payment (Ref: <b>' + transactionRef + '</b>). Your policy is now active:</p>'
                + '<ul>'
                + '  <li><b>Policy Name:</b> ' + pol.Name + ' (' + pol.Policy_Number__c + ')</li>'
                + '  <li><b>Plan:</b> ' + pol.Plan_Tier__c + ' — ' + pol.Cover_Type__c + '</li>'
                + '  <li><b>Sum Insured:</b> INR ' + pol.Sum_Insured__c.format() + '</li>'
                + '  <li><b>Coverage Period:</b> ' + String.valueOf(pol.Start_Date__c) + ' to ' + String.valueOf(pol.End_Date__c) + '</li>'
                + '  <li><b>Waiting Period Ends:</b> ' + String.valueOf(pol.Waiting_Period_End_Date__c) + '</li>'
                + '</ul>'
            );
            welcome.setWhatId(policyId);
            welcome.setSaveAsActivity(true);
            Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ welcome });
        }

        return policyId;
    }
}