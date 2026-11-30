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
}