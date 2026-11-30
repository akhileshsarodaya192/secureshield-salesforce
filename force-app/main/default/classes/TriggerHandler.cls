public virtual class TriggerHandler {

    private static Set<String> bypassedHandlers = new Set<String>();

    // Called from the trigger: new PolicyTriggerHandler().run();
    public void run() {
        if (!Trigger.isExecuting) {
            throw new TriggerHandlerException('Trigger handler called outside of trigger execution');
        }
        if (shouldBypass()) {
            return;
        }
        switch on Trigger.operationType {
            when BEFORE_INSERT   { beforeInsert(); }
            when BEFORE_UPDATE   { beforeUpdate(); }
            when BEFORE_DELETE   { beforeDelete(); }
            when AFTER_INSERT    { afterInsert(); }
            when AFTER_UPDATE    { afterUpdate(); }
            when AFTER_DELETE    { afterDelete(); }
            when AFTER_UNDELETE  { afterUndelete(); }
        }
    }

    // Bypass one handler in code (useful in tests and batch jobs)
    public static void bypass(String handlerName) { bypassedHandlers.add(handlerName); }
    public static void clearBypass(String handlerName) { bypassedHandlers.remove(handlerName); }
    public static void clearAllBypasses() { bypassedHandlers.clear(); }
    public static Boolean isBypassed(String handlerName) { return bypassedHandlers.contains(handlerName); }

    // Subclasses override this to check their own Trigger_Settings__c flag
    protected virtual Boolean isObjectBypassed(Trigger_Settings__c settings) {
        return false;
    }

    private Boolean shouldBypass() {
        Trigger_Settings__c settings = Trigger_Settings__c.getInstance();
        if (settings.Bypass_All_Triggers__c) {
            return true;
        }
        if (isBypassed(getHandlerName())) {
            return true;
        }
        return isObjectBypassed(settings);
    }

    @TestVisible
    private String getHandlerName() {
        String text = String.valueOf(this);
        return text.substring(0, text.indexOf(':'));
    }

    // Context methods, overridden by each handler as needed
    protected virtual void beforeInsert() {}
    protected virtual void beforeUpdate() {}
    protected virtual void beforeDelete() {}
    protected virtual void afterInsert() {}
    protected virtual void afterUpdate() {}
    protected virtual void afterDelete() {}
    protected virtual void afterUndelete() {}
}