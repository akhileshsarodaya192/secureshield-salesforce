@IsTest
private class PolicyIssuanceControllerTest {

    @IsTest
    static void refusalReachesTheScreenAsAReadableError() {
        Account account = new Account(Name = 'Controller Customer');
        insert account;
        Opportunity opp = new Opportunity(Name = 'Controller Deal', AccountId = account.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert opp;

        try {
            PolicyIssuanceController.issuePolicy(opp.Id, null, null, new List<PolicyIssuanceService.MemberInput>());
            Assert.fail('Expected the policy to be refused');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Closed Won'), e.getMessage());
        }
    }

    @IsTest
    static void contextIsReturnedForTheScreen() {
        Account account = new Account(Name = 'Controller Customer');
        insert account;
        Opportunity opp = new Opportunity(Name = 'Controller Deal', AccountId = account.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert opp;

        PolicyIssuanceService.IssueContext context = PolicyIssuanceController.getContext(opp.Id);

        Assert.areEqual('Controller Deal', context.opportunityName);
        Assert.isNotNull(context.blockedReason);
        Assert.isFalse(context.relationships.isEmpty());
    }
}
