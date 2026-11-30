trigger PolicyTrigger on Policy__c (
    before insert, before update,
    after insert, after update, after delete, after undelete
) {
    new PolicyTriggerHandler().run();
}