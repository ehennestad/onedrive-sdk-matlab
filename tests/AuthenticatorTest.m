classdef AuthenticatorTest < matlab.unittest.TestCase
% AuthenticatorTest - Tests for onedrive.internal.Authenticator
%
%   The responses of the Microsoft identity platform are queued in a
%   FakeHttpClient. Their JSON follows the examples of
%   https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow
%   and
%   https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-device-code
%
%   The browser login tests replace the browser with curl, which requests
%   the redirect URI that the real listener waits on.

    properties (Constant)
        ClientId = "test-client-id"
        TenantId = "test-tenant"
        Scopes = ["Files.ReadWrite", "offline_access"]
        TokenUrl = "https://login.microsoftonline.com/test-tenant/oauth2/v2.0/token"

        TokenResponse = join([ ...
            "{""token_type"": ""Bearer"",", ...
            """scope"": ""Files.ReadWrite"",", ...
            """expires_in"": 3600,", ...
            """access_token"": ""access-token-1"",", ...
            """refresh_token"": ""refresh-token-1""}"])

        DeviceAuthorizationResponse = join([ ...
            "{""user_code"": ""ABC123XYZ"",", ...
            """device_code"": ""device-code-1"",", ...
            """verification_uri"": ""https://microsoft.com/devicelogin"",", ...
            """expires_in"": 900,", ...
            """interval"": 5,", ...
            """message"": ""To sign in, use a web browser to open the page", ...
            "https://microsoft.com/devicelogin and enter the code ABC123XYZ to authenticate.""}"])
    end

    properties
        HttpClient
        TokenStore
        Authenticator

        % AuthorizationUrl - URL that the authenticator opened in the browser
        AuthorizationUrl (1,1) string = ""

        % PauseDurations - Arguments of the calls to the pause function
        PauseDurations (1,:) double = []
    end

    methods (TestMethodSetup)
        function createAuthenticator(testCase)
            testCase.HttpClient = FakeHttpClient();
            testCase.TokenStore = onedrive.internal.MemoryTokenStore();
            testCase.Authenticator = testCase.createAuthenticatorWithStore(testCase.TokenStore);
        end
    end

    methods (Test)
        function browserLoginRedeemsCodeWithPkce(testCase)
            testCase.assumeTrue(isunix, "The browser is replaced with curl in a background shell.")
            testCase.Authenticator.BrowserFcn = ...
                @(url) testCase.requestRedirect(url, "code=the%2Fcode&state=<state>");
            testCase.HttpClient.queueJsonResponse(200, testCase.TokenResponse)

            testCase.loginWithBrowserQuietly(seconds(20))

            authorization = parseQueryString(extractAfter(testCase.AuthorizationUrl, "?"));
            testCase.verifyTrue(startsWith(testCase.AuthorizationUrl, ...
                "https://login.microsoftonline.com/test-tenant/oauth2/v2.0/authorize?"))
            testCase.verifyEqual(authorization.client_id, testCase.ClientId)
            testCase.verifyEqual(authorization.response_type, "code")
            testCase.verifyEqual(authorization.response_mode, "query")
            testCase.verifyEqual(authorization.scope, "Files.ReadWrite offline_access")
            testCase.verifyEqual(authorization.code_challenge_method, "S256")
            testCase.verifyMatches(authorization.redirect_uri, "^http://localhost:\d+$")

            testCase.verifyEqual(testCase.HttpClient.Uris.EncodedURI, testCase.TokenUrl)
            form = parseFormBody(testCase.HttpClient.Requests);
            testCase.verifyEqual(form.grant_type, "authorization_code")
            testCase.verifyEqual(form.client_id, testCase.ClientId)
            testCase.verifyEqual(form.code, "the/code")
            testCase.verifyEqual(form.redirect_uri, authorization.redirect_uri)
            testCase.verifyEqual( ...
                onedrive.internal.computeCodeChallenge(form.code_verifier), ...
                authorization.code_challenge)

            testCase.verifyTrue(testCase.Authenticator.IsLoggedIn)
            testCase.verifyEqual(testCase.Authenticator.getAccessToken(), "access-token-1")
            testCase.verifyEqual(testCase.TokenStore.readToken(), "refresh-token-1")
        end

        function browserLoginReportsAuthorizationError(testCase)
            testCase.assumeTrue(isunix, "The browser is replaced with curl in a background shell.")
            testCase.Authenticator.BrowserFcn = @(url) testCase.requestRedirect(url, ...
                "error=access_denied&error_description=The+user+denied+access&state=<state>");

            testCase.verifyError(@() testCase.loginWithBrowserQuietly(seconds(20)), ...
                "onedrive:Login:AuthorizationFailed")

            testCase.verifyEmpty(testCase.HttpClient.Requests)
            testCase.verifyFalse(testCase.Authenticator.IsLoggedIn)
        end

        function browserLoginRejectsRedirectWithOtherState(testCase)
            testCase.assumeTrue(isunix, "The browser is replaced with curl in a background shell.")
            testCase.Authenticator.BrowserFcn = ...
                @(url) testCase.requestRedirect(url, "code=the-code&state=another-state");

            testCase.verifyError(@() testCase.loginWithBrowserQuietly(seconds(20)), ...
                "onedrive:Login:StateMismatch")

            testCase.verifyEmpty(testCase.HttpClient.Requests)
        end

        function browserLoginTimesOutWithoutRedirect(testCase)
            testCase.Authenticator.BrowserFcn = @(url) [];

            testCase.verifyError(@() testCase.loginWithBrowserQuietly(seconds(1)), ...
                "onedrive:Login:Timeout")
        end

        function deviceCodeLoginPollsUntilAuthorized(testCase)
            testCase.HttpClient.queueJsonResponse(200, testCase.DeviceAuthorizationResponse)
            testCase.HttpClient.queueJsonResponse(400, createErrorResponse("authorization_pending"))
            testCase.HttpClient.queueJsonResponse(200, testCase.TokenResponse)

            output = testCase.loginWithDeviceCodeQuietly();

            testCase.verifySubstring(output, "enter the code ABC123XYZ")
            testCase.verifyEqual(testCase.PauseDurations, [5 5])

            uris = string({testCase.HttpClient.Uris.EncodedURI});
            testCase.verifyEqual(uris(1), ...
                "https://login.microsoftonline.com/test-tenant/oauth2/v2.0/devicecode")
            testCase.verifyEqual(uris(2:3), [testCase.TokenUrl, testCase.TokenUrl])

            deviceForm = parseFormBody(testCase.HttpClient.Requests(1));
            testCase.verifyEqual(deviceForm.client_id, testCase.ClientId)
            testCase.verifyEqual(deviceForm.scope, "Files.ReadWrite offline_access")

            tokenForm = parseFormBody(testCase.HttpClient.Requests(3));
            testCase.verifyEqual(tokenForm.grant_type, "urn:ietf:params:oauth:grant-type:device_code")
            testCase.verifyEqual(tokenForm.client_id, testCase.ClientId)
            testCase.verifyEqual(tokenForm.device_code, "device-code-1")

            testCase.verifyEqual(testCase.Authenticator.getAccessToken(), "access-token-1")
            testCase.verifyEqual(testCase.TokenStore.readToken(), "refresh-token-1")
        end

        function deviceCodeLoginReportsDeclinedAuthorization(testCase)
            testCase.HttpClient.queueJsonResponse(200, testCase.DeviceAuthorizationResponse)
            testCase.HttpClient.queueJsonResponse(400, createErrorResponse("authorization_declined"))

            testCase.verifyError(@() testCase.loginWithDeviceCodeQuietly(), ...
                "onedrive:Login:TokenRequestFailed")

            testCase.verifyFalse(testCase.Authenticator.IsLoggedIn)
        end

        function accessTokenIsRedeemedFromStoredRefreshToken(testCase)
            store = onedrive.internal.MemoryTokenStore("stored-refresh-token");
            authenticator = testCase.createAuthenticatorWithStore(store);
            testCase.HttpClient.queueJsonResponse(200, testCase.TokenResponse)

            testCase.verifyTrue(authenticator.IsLoggedIn)
            firstToken = authenticator.getAccessToken();
            secondToken = authenticator.getAccessToken();

            testCase.verifyEqual(firstToken, "access-token-1")
            testCase.verifyEqual(secondToken, "access-token-1")
            testCase.verifyNumElements(testCase.HttpClient.Requests, 1, ...
                "A token that has not expired must be reused.")

            form = parseFormBody(testCase.HttpClient.Requests);
            testCase.verifyEqual(form.grant_type, "refresh_token")
            testCase.verifyEqual(form.client_id, testCase.ClientId)
            testCase.verifyEqual(form.refresh_token, "stored-refresh-token")
            testCase.verifyEqual(store.readToken(), "refresh-token-1", ...
                "The refresh token of the response must replace the redeemed one.")
        end

        function accessTokenWithoutLoginIsAnError(testCase)
            testCase.verifyFalse(testCase.Authenticator.IsLoggedIn)
            testCase.verifyError(@() testCase.Authenticator.getAccessToken(), ...
                "onedrive:Login:NotLoggedIn")
            testCase.verifyEmpty(testCase.HttpClient.Requests)
        end

        function rejectedRefreshTokenEndsLogin(testCase)
            store = onedrive.internal.MemoryTokenStore("stored-refresh-token");
            authenticator = testCase.createAuthenticatorWithStore(store);
            testCase.HttpClient.queueJsonResponse(400, createErrorResponse("invalid_grant"))

            testCase.verifyError(@() authenticator.getAccessToken(), ...
                "onedrive:Login:LoginExpired")

            testCase.verifyFalse(authenticator.IsLoggedIn)
            testCase.verifyEqual(store.readToken(), "")
        end

        function otherTokenErrorKeepsLogin(testCase)
            store = onedrive.internal.MemoryTokenStore("stored-refresh-token");
            authenticator = testCase.createAuthenticatorWithStore(store);
            testCase.HttpClient.queueJsonResponse(400, createErrorResponse("temporarily_unavailable"))

            testCase.verifyError(@() authenticator.getAccessToken(), ...
                "onedrive:Login:TokenRequestFailed")

            testCase.verifyTrue(authenticator.IsLoggedIn)
            testCase.verifyEqual(store.readToken(), "stored-refresh-token")
        end

        function logoutRemovesStoredToken(testCase)
            store = onedrive.internal.MemoryTokenStore("stored-refresh-token");
            authenticator = testCase.createAuthenticatorWithStore(store);

            authenticator.logout()

            testCase.verifyFalse(authenticator.IsLoggedIn)
            testCase.verifyEqual(store.readToken(), "")
        end
    end

    methods (Access = private)
        function authenticator = createAuthenticatorWithStore(testCase, tokenStore)
            authenticator = onedrive.internal.Authenticator(testCase.ClientId, ...
                testCase.TenantId, testCase.Scopes, testCase.HttpClient, tokenStore);
            authenticator.PauseFcn = @(duration) testCase.recordPause(duration);
        end

        function recordPause(testCase, duration)
            testCase.PauseDurations(end+1) = duration;
        end

        function requestRedirect(testCase, authorizationUrl, redirectQuery)
        % requestRedirect - Act as the browser at the end of a sign-in
        %
        %   Requests the redirect URI of the authorization URL with
        %   redirectQuery, in which "<state>" stands for the state of the
        %   authorization URL. curl runs in the background, because the
        %   authenticator answers the request after this function returns.
            testCase.AuthorizationUrl = authorizationUrl;
            authorization = parseQueryString(extractAfter(authorizationUrl, "?"));
            redirectUrl = authorization.redirect_uri + "/?" ...
                + replace(redirectQuery, "<state>", authorization.state);
            system(sprintf("curl --silent --max-time 10 '%s' > /dev/null 2>&1 &", redirectUrl));
        end

        function loginWithBrowserQuietly(testCase, timeout) %#ok<INUSD> Used in evalc
            evalc("testCase.Authenticator.loginWithBrowser(timeout)");
        end

        function output = loginWithDeviceCodeQuietly(testCase) %#ok<MANU> Used in evalc
            output = evalc("testCase.Authenticator.loginWithDeviceCode()");
        end
    end
end

function jsonText = createErrorResponse(errorCode)
% createErrorResponse - Error response of the token endpoint
%
%   The fields are those of a response observed from
%   https://login.microsoftonline.com/organizations/oauth2/v2.0/token
    jsonText = jsonencode(struct( ...
        "error", errorCode, ...
        "error_description", "AADSTS00000: Description of " + errorCode + ".", ...
        "error_codes", 0, ...
        "timestamp", "2026-12-25 11:49:11Z", ...
        "trace_id", "00000000-0000-0000-0000-000000000000", ...
        "correlation_id", "00000000-0000-0000-0000-000000000000", ...
        "error_uri", "https://login.microsoftonline.com/error?code=0"));
end
