// Creates one Health product per plan tier and prices each in the Standard Price Book.
// Safe to run more than once: it only adds what is missing.
// The list price is 0 because the real price is the premium calculated for each quote.

Pricebook2 standard = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1];

Map<String, String> names = new Map<String, String>{
    'HEALTH-BASIC' => 'Health Insurance - Basic',
    'HEALTH-GOLD' => 'Health Insurance - Gold',
    'HEALTH-PLATINUM' => 'Health Insurance - Platinum'
};

Map<String, Product2> productsByCode = new Map<String, Product2>();
for (Product2 existing : [SELECT Id, ProductCode FROM Product2 WHERE ProductCode IN :names.keySet()]) {
    productsByCode.put(existing.ProductCode, existing);
}

List<Product2> newProducts = new List<Product2>();
for (String code : names.keySet()) {
    if (!productsByCode.containsKey(code)) {
        newProducts.add(new Product2(
            Name = names.get(code),
            ProductCode = code,
            IsActive = true,
            Description = 'Premium is calculated for each quote by the Quote Builder'
        ));
    }
}
insert newProducts;
for (Product2 created : newProducts) {
    productsByCode.put(created.ProductCode, created);
}

Set<Id> productIds = new Set<Id>();
for (Product2 product : productsByCode.values()) {
    productIds.add(product.Id);
}
Set<Id> alreadyPriced = new Set<Id>();
for (PricebookEntry entry : [
    SELECT Product2Id FROM PricebookEntry
    WHERE Pricebook2Id = :standard.Id AND Product2Id IN :productIds
]) {
    alreadyPriced.add(entry.Product2Id);
}

List<PricebookEntry> newEntries = new List<PricebookEntry>();
for (Product2 product : productsByCode.values()) {
    if (!alreadyPriced.contains(product.Id)) {
        newEntries.add(new PricebookEntry(
            Pricebook2Id = standard.Id,
            Product2Id = product.Id,
            UnitPrice = 0,
            IsActive = true
        ));
    }
}
insert newEntries;

System.debug('Products added: ' + newProducts.size() + ', price book entries added: ' + newEntries.size());
