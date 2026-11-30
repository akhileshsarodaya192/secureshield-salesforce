// without sharing: the Account totals are system-calculated, so they must be
// updated even when the user who changed the policy can't edit the Account.
public without sharing class PolicyService {

    public static final String STATUS_DRAFT = 'Draft';
    public static final String STATUS_ACTIVE = 'Active';
    public static final String STATUS_CANCELLED = 'Cancelled';
    public static final String STATUS_EXPIRED = 'Expired';

    public static void validateDates(List<Policy__c> policies) {
        for (Policy__c p : policies) {
            if (p.Start_Date__c != null && p.End_Date__c != null && p.End_Date__c <= p.Start_Date__c) {
                p.End_Date__c.addError('End date must be after the start date.');
            }
        }
    }

    public static void blockReactivation(List<Policy__c> policies, Map<Id, Policy__c> oldMap) {
        for (Policy__c p : policies) {
            Policy__c old = oldMap.get(p.Id);
            Boolean wasClosed = old.Status__c == STATUS_CANCELLED || old.Status__c == STATUS_EXPIRED;
            if (wasClosed && p.Status__c == STATUS_ACTIVE) {
                p.Status__c.addError('A ' + old.Status__c + ' policy cannot be made Active again. Create a renewal instead.');
            }
        }
    }

    // Only accounts whose totals could actually change
    public static Set<Id> collectAccountIds(List<Policy__c> policies, Map<Id, Policy__c> oldMap) {
        Set<Id> accountIds = new Set<Id>();
        for (Policy__c p : policies) {
            Policy__c old = (oldMap == null) ? null : oldMap.get(p.Id);
            Boolean relevant = old == null
                || p.Status__c != old.Status__c
                || p.Annual_Premium__c != old.Annual_Premium__c
                || p.Account__c != old.Account__c;
            if (!relevant) {
                continue;
            }
            if (p.Account__c != null) {
                accountIds.add(p.Account__c);
            }
            if (old != null && old.Account__c != null) {
                accountIds.add(old.Account__c);
            }
        }
        return accountIds;
    }

    // One aggregate query and one update, however many policies changed
    public static void recalculateAccountTotals(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }
        Map<Id, Account> toUpdate = new Map<Id, Account>();
        for (Id accountId : accountIds) {
            toUpdate.put(accountId, new Account(
                Id = accountId, Active_Policy_Count__c = 0, Total_Active_Premium__c = 0));
        }
        for (AggregateResult ar : [
            SELECT Account__c acc, COUNT(Id) cnt, SUM(Annual_Premium__c) total
            FROM Policy__c
            WHERE Account__c IN :accountIds AND Status__c = :STATUS_ACTIVE
            GROUP BY Account__c
        ]) {
            Account a = toUpdate.get((Id) ar.get('acc'));
            a.Active_Policy_Count__c = (Integer) ar.get('cnt');
            a.Total_Active_Premium__c = (Decimal) ar.get('total');
        }
        update toUpdate.values();
    }
}