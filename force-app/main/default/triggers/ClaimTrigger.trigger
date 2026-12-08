trigger ClaimTrigger on Claim__c (before insert, after insert, after update, after delete, after undelete) {

    new ClaimTriggerHandler().run();
    
}