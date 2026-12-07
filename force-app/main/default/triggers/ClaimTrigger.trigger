trigger ClaimTrigger on Claim__c (after insert){

    new ClaimTriggerHandler().run();
}
