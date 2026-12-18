public with sharing class QuoteDeliveryController {

    private static final String PORTAL_PAYMENT_BASE_URL =
        'https://orgfarm-70d444d46b-dev-ed.develop.my.site.com/secureshieldportal/pay-quote?quoteId=';

    @AuraEnabled
    public static String sendQuote(Id quoteId, String recipientEmail, String recipientPhone) {
        if (quoteId == null) {
            throw new AuraHandledException('Quote ID is required.');
        }

        Quote q = [
            SELECT Id, QuoteNumber, Name, GrandTotal, Plan_Tier__c, Cover_Type__c,
                   Sum_Insured__c, ExpirationDate, OpportunityId, ContactId,
                   Contact.FirstName, Contact.Email, Contact.Phone, Contact.MobilePhone
            FROM Quote
            WHERE Id = :quoteId
            WITH SYSTEM_MODE
            LIMIT 1
        ];

        String emailTo = String.isNotBlank(recipientEmail) ? recipientEmail : q.Contact?.Email;
        String phoneTo = String.isNotBlank(recipientPhone)
            ? recipientPhone
            : (String.isNotBlank(q.Contact?.MobilePhone) ? q.Contact.MobilePhone : q.Contact?.Phone);

        if (String.isBlank(emailTo)) {
            throw new AuraHandledException('Recipient email address is required.');
        }

        String paymentUrl = PORTAL_PAYMENT_BASE_URL + q.Id;

        // 1. Send HTML Email with embedded "Pay 1st Premium" button
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(new List<String>{ emailTo });
        mail.setSubject('Your SecureShield Health Insurance Quote — ' + q.QuoteNumber);
        mail.setHtmlBody(buildQuoteEmailHtml(q, paymentUrl));
        mail.setSaveAsActivity(true);
        mail.setWhatId(q.OpportunityId);
        Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mail });

        // 2. Dispatch SMS (logged to Integration_Log__c; wire Twilio/MSG91 Named Credential here for live SMS)
        if (String.isNotBlank(phoneTo)) {
            IntegrationLogger.write(new List<Integration_Log__c>{
                new Integration_Log__c(
                    Source_System__c = 'Payment Gateway',
                    Direction__c = 'Outbound',
                    Status__c = 'Success',
                    Related_Object__c = 'Quote',
                    Related_Record_Id__c = q.Id,
                    Request_Body__c = 'SMS to ' + phoneTo + ': Your SecureShield Quote ' + q.QuoteNumber
                        + ' (INR ' + q.GrandTotal + ') is ready. Pay 1st premium here: ' + paymentUrl
                )
            });
        }

        // 3. Stamp Quote so the Record-Triggered Follow-Up Flow starts its Scheduled Paths
        update as user new Quote(
            Id = q.Id,
            Status = 'Presented',
            Payment_Link__c = paymentUrl,
            Sent_via_Email_SMS__c = true
        );

        return paymentUrl;
    }

    private static String buildQuoteEmailHtml(Quote q, String paymentUrl) {
        String firstName = String.isNotBlank(q.Contact?.FirstName) ? q.Contact.FirstName : 'Valued Customer';
        return ''
            + '<div style="font-family:Arial,sans-serif;max-width:600px;margin:auto;border:1px solid #e2e8f0;border-radius:8px;overflow:hidden;">'
            + '  <div style="background:#1B365D;color:#ffffff;padding:20px;">'
            + '    <h2 style="margin:0;">SecureShield Health Insurance</h2>'
            + '    <p style="margin:4px 0 0 0;font-size:13px;">Quote #' + q.QuoteNumber + '</p>'
            + '  </div>'
            + '  <div style="padding:24px;color:#1a202c;">'
            + '    <p>Hi ' + firstName + ',</p>'
            + '    <p>Thank you for choosing SecureShield. Here is a summary of your personalized health insurance quote:</p>'
            + '    <table style="width:100%;border-collapse:collapse;margin:16px 0;font-size:14px;">'
            + '      <tr><td style="padding:8px;border-bottom:1px solid #e2e8f0;"><b>Plan Tier</b></td><td style="padding:8px;border-bottom:1px solid #e2e8f0;">' + q.Plan_Tier__c + '</td></tr>'
            + '      <tr><td style="padding:8px;border-bottom:1px solid #e2e8f0;"><b>Cover Type</b></td><td style="padding:8px;border-bottom:1px solid #e2e8f0;">' + q.Cover_Type__c + '</td></tr>'
            + '      <tr><td style="padding:8px;border-bottom:1px solid #e2e8f0;"><b>Sum Insured</b></td><td style="padding:8px;border-bottom:1px solid #e2e8f0;">INR ' + q.Sum_Insured__c.format() + '</td></tr>'
            + '      <tr><td style="padding:8px;border-bottom:1px solid #e2e8f0;"><b>Annual Premium</b></td><td style="padding:8px;border-bottom:1px solid #e2e8f0;"><b>INR ' + q.GrandTotal.format() + '</b></td></tr>'
            + '    </table>'
            + '    <div style="text-align:center;margin:28px 0;">'
            + '      <a href="' + paymentUrl + '" style="background:#0176D3;color:#ffffff;padding:12px 28px;text-decoration:none;border-radius:6px;font-weight:bold;display:inline-block;">Pay 1st Premium & Activate Policy</a>'
            + '    </div>'
            + '    <p style="font-size:12px;color:#64748b;">This quote is valid until ' + String.valueOf(q.ExpirationDate) + '.</p>'
            + '  </div>'
            + '</div>';
    }
}