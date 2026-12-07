@IsTest
private class PaymentTriggerHandlerTest {

    private static void markPaid(List<Id> paymentIds) {
        List<Premium_Payment__c> updates = new List<Premium_Payment__c>();
        for (Id paymentId : paymentIds) {
            updates.add(new Premium_Payment__c(Id = paymentId, Status__c = 'Paid'));
        }
        update updates;
    }

    @IsTest
    static void tenFirstPaymentsActivateTenPoliciesTogether() {
        List<Policy__c> policies = PaymentTestData.draftPolicies(10, 'Monthly', 'Individual', 12000, 1);
        List<Id> firstIds = new List<Id>();
        for (Policy__c policy : policies) {
            firstIds.add(PaymentTestData.installment(policy.Id, 1).Id);
        }

        Test.startTest();
        markPaid(firstIds);
        Test.stopTest();

        for (Policy__c policy : policies) {
            Assert.areEqual('Active', PaymentTestData.reload(policy.Id).Status__c);
            Assert.areEqual(12, PaymentTestData.schedule(policy.Id).size());
            Assert.areEqual(Date.today(), PaymentTestData.installment(policy.Id, 1).Paid_Date__c);
        }
        Assert.areEqual(1, [SELECT Active_Policy_Count__c FROM Account WHERE Id = :policies[0].Account__c].Active_Policy_Count__c,
            'Activating the policy refreshes the Account totals');
    }

    @IsTest
    static void existingScheduleIsNotDuplicated() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
        insert new Premium_Payment__c(Policy__c = policy.Id, Installment_Number__c = 2,
            Amount__c = 1000, Due_Date__c = Date.today().addMonths(1), Status__c = 'Due');

        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 1).Id });

        Assert.areEqual('Active', PaymentTestData.reload(policy.Id).Status__c);
        Assert.areEqual(2, PaymentTestData.schedule(policy.Id).size());
    }

    @IsTest
    static void payingALaterInstalmentDoesNotActivateADraftPolicy() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
        insert new Premium_Payment__c(Policy__c = policy.Id, Installment_Number__c = 2,
            Amount__c = 1000, Due_Date__c = Date.today().addMonths(1), Status__c = 'Due');

        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 2).Id });

        Policy__c reloaded = PaymentTestData.reload(policy.Id);
        Assert.areEqual('Draft', reloaded.Status__c);
        Assert.areEqual(Date.today(), reloaded.Next_Due_Date__c, 'Installment 1 is still the next one due');
    }

    @IsTest
    static void nextDueDateFollowsInstalmentsPaidDirectly() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 1).Id });

        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 2).Id });

        Assert.areEqual(PaymentTestData.installment(policy.Id, 3).Due_Date__c,
            PaymentTestData.reload(policy.Id).Next_Due_Date__c);
    }

    @IsTest
    static void lastInstalmentClearsTheNextDueDate() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Half-yearly', 'Individual', 12000, 1)[0];
        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 1).Id });
        Assert.isNotNull(PaymentTestData.reload(policy.Id).Next_Due_Date__c);

        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 2).Id });

        Assert.isNull(PaymentTestData.reload(policy.Id).Next_Due_Date__c);
        Assert.areEqual('Active', PaymentTestData.reload(policy.Id).Status__c);
    }

    @IsTest
    static void updatesThatAreNotPaymentsAreIgnored() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];

        update new Premium_Payment__c(Id = PaymentTestData.installment(policy.Id, 1).Id,
            Status__c = 'Overdue', Late_Fee__c = 20);

        Policy__c reloaded = PaymentTestData.reload(policy.Id);
        Assert.areEqual('Draft', reloaded.Status__c);
        Assert.isNull(reloaded.Next_Due_Date__c);
        Assert.areEqual(1, PaymentTestData.schedule(policy.Id).size());
    }

    @IsTest
    static void codeBypassSkipsTheHandler() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
        TriggerHandler.bypass('PaymentTriggerHandler');

        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 1).Id });
        TriggerHandler.clearBypass('PaymentTriggerHandler');

        Assert.areEqual('Draft', PaymentTestData.reload(policy.Id).Status__c);
        Assert.areEqual(1, PaymentTestData.schedule(policy.Id).size());
    }

    @IsTest
    static void customSettingBypassSkipsTheHandler() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
        Trigger_Settings__c settings = Trigger_Settings__c.getOrgDefaults();
        settings.Bypass_Payment_Trigger__c = true;
        upsert settings;

        markPaid(new List<Id>{ PaymentTestData.installment(policy.Id, 1).Id });

        Assert.areEqual('Draft', PaymentTestData.reload(policy.Id).Status__c);
    }

    @IsTest
    static void failedActivationBlocksThePayment() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Family Floater', 12000, 1)[0];
        Id firstId = PaymentTestData.installment(policy.Id, 1).Id;

        try {
            markPaid(new List<Id>{ firstId });
            Assert.fail('Expected the payment to be blocked');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('Floater Needs Two Members'), e.getMessage());
        }
        Assert.areEqual('Due', PaymentTestData.installment(policy.Id, 1).Status__c);
    }
}
