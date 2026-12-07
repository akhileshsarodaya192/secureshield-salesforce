public without sharing class IntegrationLogger {

    public static final String SOURCE_FRAUD = 'Fraud Service';
    public static final String DIRECTION_OUTBOUND = 'Outbound';
    public static final String STATUS_SUCCESS = 'Success';
    public static final String STATUS_FAILED = 'Failed';
    public static final String STATUS_RETRY = 'Retry Pending';

    // Cuts text down to the field's real length, so a long API response
    // can never make the log insert fail.
    public static String truncate(String value, Schema.DescribeFieldResult field) {
        if (value == null) {
            return null;
        }
        Integer maxLength = field.getLength();
        return value.length() > maxLength ? value.substring(0, maxLength) : value;
    }

    // Logging must never break the business process, so failures here are ignored.
    public static void write(List<Integration_Log__c> logs) {
        if (logs == null || logs.isEmpty()) {
            return;
        }
        Database.insert(logs, false);
    }
}
