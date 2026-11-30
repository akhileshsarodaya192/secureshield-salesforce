Trigger_Settings__c s = Trigger_Settings__c.getOrgDefaults();
s.Bypass_All_Triggers__c = false;
upsert s;