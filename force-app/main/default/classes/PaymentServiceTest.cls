@IsTest
private class PaymentServiceTest {

    private static Policy__c monthlyPolicy() {
        return PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 12000, 1)[0];
    }

    private static void assertPaymentFails(Id paymentId, String method, String reference, String expected) {
        try {
            PaymentService.recordPayment(paymentId, method, reference);
            Assert.fail('Expected the payment to be refused');
        } catch (PaymentService.PaymentException e) {
            Assert.isTrue(e.getMessage().contains(expected), 'Expected "' + expected + '" in: ' + e.getMessage());
        }
    }

    @IsTest
    static void firstPaymentActivatesThePolicyAndSchedulesTheYear() {
        Policy__c policy = monthlyPolicy();
        Premium_Payment__c first = PaymentTestData.installment(policy.Id, 1);

        PaymentService.PaymentResult result = PaymentService.recordPayment(first.Id, 'Debit Card', null);

        Assert.isTrue(result.policyActivated);
        Assert.areEqual('Active', result.policyStatus);
        Assert.areEqual(1000.00, result.amountPaid);
        Assert.areEqual(11, result.instalmentsLeft);
        Assert.isTrue(result.transactionId.startsWith('TXN-'));

        Policy__c reloaded = PaymentTestData.reload(policy.Id);
        Assert.areEqual('Active', reloaded.Status__c);
        Assert.areEqual(reloaded.Start_Date__c.addMonths(1), reloaded.Next_Due_Date__c);

        List<Premium_Payment__c> schedule = PaymentTestData.schedule(policy.Id);
        Assert.areEqual(12, schedule.size());
        Decimal total = 0;
        for (Premium_Payment__c row : schedule) {
            Integer n = row.Installment_Number__c.intValue();
            total += row.Amount__c;
            Assert.areEqual(reloaded.Start_Date__c.addMonths(n - 1), row.Due_Date__c);
            Assert.areEqual(n == 1 ? 'Paid' : 'Due', row.Status__c);
        }
        Assert.areEqual(12000, total);

        Premium_Payment__c paid = PaymentTestData.installment(policy.Id, 1);
        Assert.areEqual('Debit Card', paid.Payment_Method__c);
        Assert.areEqual(Date.today(), paid.Paid_Date__c);
        Assert.areEqual(result.transactionId, paid.Transaction_ID__c);
    }

    @IsTest
    static void annualPolicyHasASingleInstalment() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Annual', 'Individual', 12000, 1)[0];

        PaymentService.PaymentResult result = PaymentService.recordPayment(
            PaymentTestData.installment(policy.Id, 1).Id, 'Credit Card', null);

        Assert.isTrue(result.policyActivated);
        Assert.areEqual(0, result.instalmentsLeft);
        Assert.areEqual(1, PaymentTestData.schedule(policy.Id).size());
        Assert.isNull(PaymentTestData.reload(policy.Id).Next_Due_Date__c);
    }

    @IsTest
    static void quarterlyAndHalfYearlySchedulesSplitEvenly() {
        Policy__c quarterly = PaymentTestData.draftPolicies(1, 'Quarterly', 'Individual', 10000, 1)[0];
        Policy__c halfYearly = PaymentTestData.draftPolicies(1, 'Half-yearly', 'Individual', 10000, 1)[0];

        PaymentService.recordPayment(PaymentTestData.installment(quarterly.Id, 1).Id, 'UPI', 'UTR1');
        PaymentService.recordPayment(PaymentTestData.installment(halfYearly.Id, 1).Id, 'UPI', 'UTR2');

        List<Premium_Payment__c> q = PaymentTestData.schedule(quarterly.Id);
        Assert.areEqual(4, q.size());
        for (Premium_Payment__c row : q) {
            Assert.areEqual(2500, row.Amount__c);
        }
        Assert.areEqual(PaymentTestData.reload(quarterly.Id).Start_Date__c.addMonths(9), q[3].Due_Date__c);

        List<Premium_Payment__c> h = PaymentTestData.schedule(halfYearly.Id);
        Assert.areEqual(2, h.size());
        Assert.areEqual(5000, h[1].Amount__c);
        Assert.areEqual(PaymentTestData.reload(halfYearly.Id).Start_Date__c.addMonths(6), h[1].Due_Date__c);
    }

    @IsTest
    static void roundingLandsOnTheLastInstalment() {
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Individual', 10000, 1)[0];

        PaymentService.recordPayment(PaymentTestData.installment(policy.Id, 1).Id, 'Debit Card', null);

        List<Premium_Payment__c> schedule = PaymentTestData.schedule(policy.Id);
        Decimal total = 0;
        for (Premium_Payment__c row : schedule) {
            total += row.Amount__c;
        }
        Assert.areEqual(10000, total);
        Assert.areEqual(833.33, schedule[0].Amount__c);
        Assert.areEqual(833.33, schedule[10].Amount__c);
        Assert.areEqual(833.37, schedule[11].Amount__c);
    }

    @IsTest
    static void laterInstalmentLeavesThePolicyStatusAlone() {
        Policy__c policy = monthlyPolicy();
        PaymentService.recordPayment(PaymentTestData.installment(policy.Id, 1).Id, 'Debit Card', null);

        PaymentService.PaymentResult second = PaymentService.recordPayment(
            PaymentTestData.installment(policy.Id, 2).Id, 'Debit Card', null);

        Assert.isFalse(second.policyActivated);
        Assert.areEqual(10, second.instalmentsLeft);
        Policy__c reloaded = PaymentTestData.reload(policy.Id);
        Assert.areEqual('Active', reloaded.Status__c);
        Assert.areEqual(PaymentTestData.installment(policy.Id, 3).Due_Date__c, reloaded.Next_Due_Date__c);
        Assert.areEqual(12, PaymentTestData.schedule(policy.Id).size());
    }

    @IsTest
    static void paidInstalmentCannotBePaidTwice() {
        Policy__c policy = monthlyPolicy();
        Id firstId = PaymentTestData.installment(policy.Id, 1).Id;
        PaymentService.recordPayment(firstId, 'Debit Card', null);

        assertPaymentFails(firstId, 'Debit Card', null, 'already Paid');
    }

    @IsTest
    static void instalmentsMustBePaidInOrder() {
        Policy__c policy = monthlyPolicy();
        PaymentService.recordPayment(PaymentTestData.installment(policy.Id, 1).Id, 'Debit Card', null);

        assertPaymentFails(PaymentTestData.installment(policy.Id, 3).Id, 'Debit Card', null,
            'Installment 2 must be paid first');
        Assert.areEqual('Due', PaymentTestData.installment(policy.Id, 3).Status__c);
    }

    @IsTest
    static void methodAndReferenceAreChecked() {
        Policy__c policy = monthlyPolicy();
        Id firstId = PaymentTestData.installment(policy.Id, 1).Id;

        assertPaymentFails(firstId, null, null, 'Choose a payment method');
        assertPaymentFails(firstId, 'Barter', null, 'not supported');
        assertPaymentFails(firstId, 'UPI', '  ', 'UPI reference');
        assertPaymentFails(firstId, 'Net Banking', null, 'Net Banking reference');
        Assert.areEqual('Due', PaymentTestData.installment(policy.Id, 1).Status__c);

        PaymentService.PaymentResult result = PaymentService.recordPayment(firstId, 'UPI', ' UTR-998877 ');
        Assert.areEqual('UTR-998877', result.transactionId);
        Assert.areEqual('UTR-998877', PaymentTestData.installment(policy.Id, 1).Transaction_ID__c);
    }

    @IsTest
    static void overdueInstalmentIncludesItsLateFee() {
        Policy__c policy = monthlyPolicy();
        PaymentService.recordPayment(PaymentTestData.installment(policy.Id, 1).Id, 'Debit Card', null);
        Premium_Payment__c second = PaymentTestData.installment(policy.Id, 2);
        update new Premium_Payment__c(Id = second.Id, Status__c = 'Overdue', Late_Fee__c = 20);

        PaymentService.PaymentResult result = PaymentService.recordPayment(second.Id, 'Debit Card', null);

        Assert.areEqual(1020.00, result.amountPaid);
    }

    @IsTest
    static void policyThatCannotTakePaymentsRefusesThem() {
        Policy__c lapsed = monthlyPolicy();
        Policy__c cancelled = monthlyPolicy();
        update new Policy__c(Id = lapsed.Id, Status__c = 'Lapsed');
        update new Policy__c(Id = cancelled.Id, Status__c = 'Cancelled');

        assertPaymentFails(PaymentTestData.installment(lapsed.Id, 1).Id, 'Debit Card', null, 'Lapsed');
        assertPaymentFails(PaymentTestData.installment(cancelled.Id, 1).Id, 'Debit Card', null, 'Cancelled');
    }

    @IsTest
    static void activationFailureIsReportedAndLeavesNothingBehind() {
        // A Family Floater needs two members before it can be Active
        Policy__c policy = PaymentTestData.draftPolicies(1, 'Monthly', 'Family Floater', 12000, 1)[0];
        Id firstId = PaymentTestData.installment(policy.Id, 1).Id;

        assertPaymentFails(firstId, 'Debit Card', null, 'Floater Needs Two Members');

        Assert.areEqual('Due', PaymentTestData.installment(policy.Id, 1).Status__c);
        Assert.areEqual('Draft', PaymentTestData.reload(policy.Id).Status__c);
        Assert.areEqual(1, PaymentTestData.schedule(policy.Id).size());
    }

    @IsTest
    static void unknownPaymentIsReported() {
        assertPaymentFails(null, 'Debit Card', null, 'Payment not found');
    }

    @IsTest
    static void scheduleViewDescribesTheCard() {
        Policy__c policy = monthlyPolicy();

        PaymentService.ScheduleView before = PaymentService.getSchedule(policy.Id);
        Assert.areEqual('Draft', before.policyStatus);
        Assert.areEqual(1, before.totalCount);
        Assert.isTrue(before.canPay);
        Assert.isTrue(before.message.contains('becomes Active'));

        PaymentService.recordPayment(PaymentTestData.installment(policy.Id, 1).Id, 'Debit Card', null);
        PaymentService.recordPayment(PaymentTestData.installment(policy.Id, 2).Id, 'Debit Card', null);

        PaymentService.ScheduleView view = PaymentService.getSchedule(policy.Id);
        Assert.areEqual(12, view.totalCount);
        Assert.areEqual(2, view.paidCount);
        Assert.areEqual(2000, view.paidAmount);
        Assert.areEqual(PaymentTestData.installment(policy.Id, 3).Id, view.nextPaymentId);
        Assert.isTrue(view.canPay);
        Assert.isNull(view.message);
        Assert.areEqual('slds-text-color_success', view.rows[0].statusClass);
        Assert.areEqual('', view.rows[2].statusClass);
        Set<String> methods = new Set<String>();
        for (PaymentService.Option option : view.methods) {
            methods.add(option.value);
        }
        Assert.isTrue(methods.containsAll(new Set<String>{ 'UPI', 'Net Banking', 'Debit Card' }));
        Assert.isTrue(view.referenceMethods.contains('UPI'));
    }

    @IsTest
    static void scheduleViewExplainsWhyNothingCanBePaid() {
        Policy__c paidUp = PaymentTestData.draftPolicies(1, 'Annual', 'Individual', 12000, 1)[0];
        PaymentService.recordPayment(PaymentTestData.installment(paidUp.Id, 1).Id, 'Debit Card', null);
        PaymentService.ScheduleView done = PaymentService.getSchedule(paidUp.Id);
        Assert.isFalse(done.canPay);
        Assert.isNull(done.nextPaymentId);
        Assert.areEqual('All instalments are paid.', done.message);

        Policy__c cancelled = monthlyPolicy();
        update new Policy__c(Id = cancelled.Id, Status__c = 'Cancelled');
        PaymentService.ScheduleView blocked = PaymentService.getSchedule(cancelled.Id);
        Assert.isFalse(blocked.canPay);
        Assert.isTrue(blocked.message.contains('Cancelled'));

        try {
            PaymentService.getSchedule(null);
            Assert.fail('Expected a missing policy to be reported');
        } catch (PaymentService.PaymentException e) {
            Assert.areEqual('Policy not found.', e.getMessage());
        }
    }

    @IsTest
    static void remainingInstalmentsNeedAFrequencyAndAmounts() {
        Policy__c annual = new Policy__c(Payment_Frequency__c = 'Annual', Start_Date__c = Date.today(), Annual_Premium__c = 1200);
        Assert.isTrue(PaymentService.buildRemainingInstalments(annual, 1200).isEmpty());

        Policy__c unknown = new Policy__c(Payment_Frequency__c = 'Weekly', Start_Date__c = Date.today(), Annual_Premium__c = 1200);
        Assert.isTrue(PaymentService.buildRemainingInstalments(unknown, 100).isEmpty());

        Policy__c monthly = new Policy__c(Payment_Frequency__c = 'Monthly', Start_Date__c = Date.today(), Annual_Premium__c = 1200);
        Assert.isTrue(PaymentService.buildRemainingInstalments(monthly, null).isEmpty());
        Assert.areEqual(11, PaymentService.buildRemainingInstalments(monthly, 100).size());
    }
}
