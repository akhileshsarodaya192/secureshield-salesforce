public with sharing class PaymentService {

    public class PaymentException extends Exception {}

    public static final String PAID = 'Paid';
    public static final String DUE = 'Due';

    // Statuses from which an instalment can still be paid
    public static final Set<String> PAYABLE_STATUSES =
        new Set<String>{ 'Due', 'Overdue', 'Failed', 'Default Due' };

    // Policy statuses that can still take a payment
    @TestVisible private static final Set<String> PAYABLE_POLICY_STATUSES =
        new Set<String>{ 'Draft', 'Pending Payment', 'Active' };

    // These methods give a bank or UPI reference the customer can quote; the rest are generated
    @TestVisible private static final Set<String> REFERENCE_METHODS = new Set<String>{ 'UPI', 'Net Banking' };

    // Instalments a year for each Payment Frequency value
    public static final Map<String, Integer> PERIODS_PER_YEAR = new Map<String, Integer>{
        'Monthly' => 12,
        'Quarterly' => 4,
        'Half-yearly' => 2,
        'Annual' => 1
    };

    public class Option {
        @AuraEnabled public String label;
        @AuraEnabled public String value;

        public Option(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    public class ScheduleRow {
        @AuraEnabled public Id paymentId;
        @AuraEnabled public String name;
        @AuraEnabled public Integer installmentNumber;
        @AuraEnabled public Date dueDate;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Decimal lateFee;
        @AuraEnabled public Decimal totalDue;
        @AuraEnabled public String status;
        @AuraEnabled public Date paidDate;
        @AuraEnabled public String paymentMethod;
        @AuraEnabled public String transactionId;
        @AuraEnabled public Integer daysOverdue;
        @AuraEnabled public String statusClass;
    }

    public class ScheduleView {
        @AuraEnabled public Id policyId;
        @AuraEnabled public String policyNumber;
        @AuraEnabled public String policyStatus;
        @AuraEnabled public String paymentFrequency;
        @AuraEnabled public Decimal annualPremium;
        @AuraEnabled public Integer totalCount;
        @AuraEnabled public Integer paidCount;
        @AuraEnabled public Decimal paidAmount;
        @AuraEnabled public Id nextPaymentId;
        @AuraEnabled public Boolean canPay = false;
        @AuraEnabled public String message;
        @AuraEnabled public List<ScheduleRow> rows = new List<ScheduleRow>();
        @AuraEnabled public List<Option> methods = new List<Option>();
        @AuraEnabled public List<String> referenceMethods = new List<String>();
    }

    public class PaymentResult {
        @AuraEnabled public Id paymentId;
        @AuraEnabled public Integer installmentNumber;
        @AuraEnabled public String transactionId;
        @AuraEnabled public Decimal amountPaid;
        @AuraEnabled public String policyStatus;
        @AuraEnabled public Boolean policyActivated;
        @AuraEnabled public Integer instalmentsLeft;
    }

    // Everything the schedule card shows for one policy
    public static ScheduleView getSchedule(Id policyId) {
        List<Policy__c> policies = policyId == null ? new List<Policy__c>() : [
            SELECT Id, Policy_Number__c, Status__c, Payment_Frequency__c, Annual_Premium__c
            FROM Policy__c WHERE Id = :policyId LIMIT 1
        ];
        if (policies.isEmpty()) {
            throw new PaymentException('Policy not found.');
        }
        Policy__c policy = policies[0];

        ScheduleView view = new ScheduleView();
        view.policyId = policy.Id;
        view.policyNumber = policy.Policy_Number__c;
        view.policyStatus = policy.Status__c;
        view.paymentFrequency = policy.Payment_Frequency__c;
        view.annualPremium = policy.Annual_Premium__c;
        view.methods = optionsOf(Premium_Payment__c.Payment_Method__c.getDescribe());
        view.referenceMethods = new List<String>(REFERENCE_METHODS);
        view.paidCount = 0;
        view.paidAmount = 0;

        Boolean policyCanPay = PAYABLE_POLICY_STATUSES.contains(policy.Status__c);
        for (Premium_Payment__c payment : [
            SELECT Id, Name, Installment_Number__c, Due_Date__c, Amount__c, Late_Fee__c, Status__c, Paid_Date__c,
                   Payment_Method__c, Transaction_ID__c, Days_Overdue__c
            FROM Premium_Payment__c
            WHERE Policy__c = :policyId
            ORDER BY Installment_Number__c
        ]) {
            ScheduleRow row = new ScheduleRow();
            row.paymentId = payment.Id;
            row.name = payment.Name;
            row.installmentNumber = payment.Installment_Number__c == null ? null : payment.Installment_Number__c.intValue();
            row.dueDate = payment.Due_Date__c;
            row.amount = payment.Amount__c;
            row.lateFee = payment.Late_Fee__c;
            row.totalDue = totalDue(payment);
            row.status = payment.Status__c;
            row.paidDate = payment.Paid_Date__c;
            row.paymentMethod = payment.Payment_Method__c;
            row.transactionId = payment.Transaction_ID__c;
            row.daysOverdue = payment.Days_Overdue__c == null ? 0 : payment.Days_Overdue__c.intValue();
            row.statusClass = statusClass(payment.Status__c);
            view.rows.add(row);

            if (payment.Status__c == PAID) {
                view.paidCount++;
                view.paidAmount += row.totalDue;
            } else if (view.nextPaymentId == null && PAYABLE_STATUSES.contains(payment.Status__c)) {
                view.nextPaymentId = payment.Id;
            }
        }
        view.totalCount = view.rows.size();

        if (!policyCanPay) {
            view.message = 'This policy is ' + policy.Status__c + ', so payments cannot be recorded.';
        } else if (view.nextPaymentId == null) {
            view.message = view.totalCount == 0
                ? 'No instalments have been created for this policy.'
                : 'All instalments are paid.';
        } else {
            view.canPay = true;
            if (policy.Status__c != 'Active') {
                view.message = 'The policy becomes Active when Installment 1 is paid.';
            }
        }
        return view;
    }

    // Records one instalment as paid. The Premium Payment trigger then activates a Draft policy
    // (when this is Installment 1), creates the rest of the schedule and moves the next due date on.
    public static PaymentResult recordPayment(Id paymentId, String method, String reference) {
        List<Premium_Payment__c> payments = paymentId == null ? new List<Premium_Payment__c>() : [
            SELECT Id, Policy__c, Installment_Number__c, Amount__c, Late_Fee__c, Status__c,
                   Policy__r.Status__c, Policy__r.Policy_Number__c
            FROM Premium_Payment__c
            WHERE Id = :paymentId
            LIMIT 1
            FOR UPDATE
        ];
        if (payments.isEmpty()) {
            throw new PaymentException('Payment not found.');
        }
        Premium_Payment__c payment = payments[0];

        if (!PAYABLE_STATUSES.contains(payment.Status__c)) {
            throw new PaymentException('Installment ' + payment.Installment_Number__c + ' is already '
                + payment.Status__c + ' and cannot be paid again.');
        }
        if (!PAYABLE_POLICY_STATUSES.contains(payment.Policy__r.Status__c)) {
            throw new PaymentException('Policy ' + payment.Policy__r.Policy_Number__c + ' is '
                + payment.Policy__r.Status__c + ', so payments cannot be recorded.');
        }
        validateMethod(method, reference);

        // Instalments are paid in order
        List<Premium_Payment__c> earlier = [
            SELECT Installment_Number__c
            FROM Premium_Payment__c
            WHERE Policy__c = :payment.Policy__c
              AND Installment_Number__c < :payment.Installment_Number__c
              AND Status__c IN :PAYABLE_STATUSES
            ORDER BY Installment_Number__c
            LIMIT 1
        ];
        if (!earlier.isEmpty()) {
            throw new PaymentException('Installment ' + earlier[0].Installment_Number__c.intValue()
                + ' must be paid first.');
        }

        String policyStatusBefore = payment.Policy__r.Status__c;
        String transactionId = String.isNotBlank(reference) ? reference.trim() : newTransactionId();
        try {
            update new Premium_Payment__c(
                Id = payment.Id,
                Status__c = PAID,
                Paid_Date__c = Date.today(),
                Payment_Method__c = method,
                Transaction_ID__c = transactionId.left(50),
                Failure_Reason__c = null
            );
        } catch (DmlException e) {
            throw new PaymentException(e.getDmlMessage(0));
        }

        Policy__c policy = [SELECT Status__c FROM Policy__c WHERE Id = :payment.Policy__c];
        PaymentResult result = new PaymentResult();
        result.paymentId = payment.Id;
        result.installmentNumber = payment.Installment_Number__c.intValue();
        result.transactionId = transactionId.left(50);
        result.amountPaid = totalDue(payment);
        result.policyStatus = policy.Status__c;
        result.policyActivated = policyStatusBefore != 'Active' && policy.Status__c == 'Active';
        result.instalmentsLeft = [
            SELECT COUNT() FROM Premium_Payment__c
            WHERE Policy__c = :payment.Policy__c AND Status__c IN :PAYABLE_STATUSES
        ];
        return result;
    }

    // The instalments after the first one. The first was created when the policy was issued, so the
    // rest share what remains of the annual premium, and the last one absorbs any rounding.
    public static List<Premium_Payment__c> buildRemainingInstalments(Policy__c policy, Decimal firstAmount) {
        List<Premium_Payment__c> rows = new List<Premium_Payment__c>();
        Integer periods = PERIODS_PER_YEAR.get(policy.Payment_Frequency__c);
        if (periods == null || periods < 2 || policy.Start_Date__c == null
                || policy.Annual_Premium__c == null || firstAmount == null) {
            return rows;
        }
        Integer monthsBetween = 12 / periods;
        Decimal remaining = policy.Annual_Premium__c - firstAmount;
        Decimal perInstalment = (remaining / (periods - 1)).setScale(2);

        for (Integer k = 1; k < periods; k++) {
            Decimal amount = k < periods - 1 ? perInstalment : remaining - (perInstalment * (periods - 2));
            rows.add(new Premium_Payment__c(
                Policy__c = policy.Id,
                Installment_Number__c = k + 1,
                Amount__c = amount,
                Due_Date__c = policy.Start_Date__c.addMonths(k * monthsBetween),
                Status__c = DUE
            ));
        }
        return rows;
    }

    private static void validateMethod(String method, String reference) {
        if (String.isBlank(method)) {
            throw new PaymentException('Choose a payment method.');
        }
        Set<String> allowed = new Set<String>();
        for (Option option : optionsOf(Premium_Payment__c.Payment_Method__c.getDescribe())) {
            allowed.add(option.value);
        }
        if (!allowed.contains(method)) {
            throw new PaymentException('Payment method ' + method + ' is not supported.');
        }
        if (REFERENCE_METHODS.contains(method) && String.isBlank(reference)) {
            throw new PaymentException('Enter the ' + method + ' reference number.');
        }
    }

    private static Decimal totalDue(Premium_Payment__c payment) {
        return (payment.Amount__c == null ? 0 : payment.Amount__c)
             + (payment.Late_Fee__c == null ? 0 : payment.Late_Fee__c);
    }

    private static String statusClass(String status) {
        if (status == PAID) {
            return 'slds-text-color_success';
        }
        if (status == 'Overdue' || status == 'Failed' || status == 'Default Due') {
            return 'slds-text-color_error';
        }
        return '';
    }

    private static String newTransactionId() {
        String digits = String.valueOf(Math.abs(Crypto.getRandomInteger())).leftPad(6, '0');
        return 'TXN-' + Datetime.now().format('yyyyMMddHHmmss') + '-' + digits.right(6);
    }

    private static List<Option> optionsOf(Schema.DescribeFieldResult field) {
        List<Option> options = new List<Option>();
        for (Schema.PicklistEntry entry : field.getPicklistValues()) {
            if (entry.isActive()) {
                options.add(new Option(entry.getLabel(), entry.getValue()));
            }
        }
        return options;
    }
}
