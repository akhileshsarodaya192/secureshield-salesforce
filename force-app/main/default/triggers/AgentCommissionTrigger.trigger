trigger AgentCommissionTrigger on Agent_Commission__c (before insert, before update) {
    new AgentCommissionTriggerHandler().run();
}
