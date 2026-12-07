trigger PremiumPaymentTrigger on Premium_Payment__c (before update, after update) {
    new PaymentTriggerHandler().run();
}
