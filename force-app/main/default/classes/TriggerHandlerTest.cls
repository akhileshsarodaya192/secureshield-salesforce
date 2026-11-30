@IsTest
private class TriggerHandlerTest {

    @IsTest
    static void bypassCanBeSetAndCleared() {
        TriggerHandler.bypass('PolicyTriggerHandler');
        Assert.isTrue(TriggerHandler.isBypassed('PolicyTriggerHandler'));

        TriggerHandler.clearBypass('PolicyTriggerHandler');
        Assert.isFalse(TriggerHandler.isBypassed('PolicyTriggerHandler'));
    }

    @IsTest
    static void clearAllRemovesEveryBypass() {
        TriggerHandler.bypass('A');
        TriggerHandler.bypass('B');
        TriggerHandler.clearAllBypasses();
        Assert.isFalse(TriggerHandler.isBypassed('A'));
        Assert.isFalse(TriggerHandler.isBypassed('B'));
    }

    @IsTest
    static void runOutsideTriggerThrows() {
        try {
            new TriggerHandler().run();
            Assert.fail('Expected TriggerHandlerException');
        } catch (TriggerHandlerException e) {
            Assert.isTrue(e.getMessage().contains('outside of trigger'));
        }
    }
        // Subclass that exposes the protected defaults, so they can be called directly
    private class ExposedHandler extends TriggerHandler {
        public void callAllContexts() {
            beforeInsert();
            beforeUpdate();
            beforeDelete();
            afterInsert();
            afterUpdate();
            afterDelete();
            afterUndelete();
        }
        public Boolean callIsObjectBypassed() {
            return isObjectBypassed(new Trigger_Settings__c());
        }
    }

    @IsTest
    static void defaultContextMethodsDoNothing() {
        ExposedHandler handler = new ExposedHandler();
        handler.callAllContexts();
        Assert.isFalse(handler.callIsObjectBypassed());
    }
}