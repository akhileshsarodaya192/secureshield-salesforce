// Fake fraud API for tests: returns the status and body it is given,
// or throws a callout exception to imitate a timeout.
@IsTest
public class FraudApiMock implements HttpCalloutMock {

    public Integer statusCode = 200;
    public String body = '{"fraudScore": "42.5"}';
    public Boolean throwTimeout = false;
    public HttpRequest lastRequest;

    public FraudApiMock() {}

    public FraudApiMock(Integer statusCode, String body) {
        this.statusCode = statusCode;
        this.body = body;
    }

    public HttpResponse respond(HttpRequest request) {
        lastRequest = request;
        if (throwTimeout) {
            throw new CalloutException('Read timed out');
        }
        HttpResponse response = new HttpResponse();
        response.setStatusCode(statusCode);
        response.setStatus(statusCode == 200 ? 'OK' : 'Error');
        response.setHeader('Content-Type', 'application/json');
        response.setBody(body);
        return response;
    }
}
