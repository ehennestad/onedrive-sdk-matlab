classdef Authenticator < handle
% Authenticator - Sign in to the Microsoft identity platform and supply access tokens
%
%   authenticator = onedrive.internal.Authenticator(clientId, tenantId, ...
%       scopes, httpClient, tokenStore) creates an authenticator for the
%   app registration clientId in the tenant tenantId. It reads the refresh
%   token of an earlier login from tokenStore.
%
%   A login requests the given scopes. The scopes must include
%   "offline_access", which makes the token endpoint return the refresh
%   token that getAccessToken needs.
%
%   Authenticator methods:
%       loginWithBrowser    - Authorization code flow with PKCE in the system browser
%       loginWithDeviceCode - Device code flow
%       logout              - Forget the tokens
%       getAccessToken      - Access token that is valid for at least a minute
%
%   The requests follow
%   https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow
%   and
%   https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-device-code

    properties (SetAccess = immutable)
        ClientId (1,1) string
        TenantId (1,1) string
        Scopes (1,:) string
    end

    properties (Dependent, SetAccess = private)
        % IsLoggedIn - True if a refresh token is available
        IsLoggedIn (1,1) logical
    end

    properties (Access = {?onedrive.internal.Authenticator, ?matlab.unittest.TestCase})
        % BrowserFcn - Function that opens a URL in the system browser
        BrowserFcn (1,1) function_handle = @(url) web(url, "-browser")

        % PauseFcn - Function that waits a number of seconds
        PauseFcn (1,1) function_handle = @pause
    end

    properties (Access = private)
        HttpClient onedrive.internal.HttpClient {mustBeScalarOrEmpty}
        TokenStore % onedrive.internal.TokenStore
        RefreshToken (1,1) string = ""
        AccessToken (1,1) string = ""
        AccessTokenExpiry (1,1) datetime = NaT
    end

    properties (Constant, Access = private)
        Authority = "https://login.microsoftonline.com"

        % A token that expires within this time is replaced before use, so
        % that it is still valid when the request reaches the server
        ExpiryMargin = seconds(60)
    end

    methods
        function obj = Authenticator(clientId, tenantId, scopes, httpClient, tokenStore)
            arguments
                clientId (1,1) string
                tenantId (1,1) string
                scopes (1,:) string
                httpClient (1,1) onedrive.internal.HttpClient
                tokenStore (1,1) onedrive.internal.TokenStore
            end

            obj.ClientId = clientId;
            obj.TenantId = tenantId;
            obj.Scopes = scopes;
            obj.HttpClient = httpClient;
            obj.TokenStore = tokenStore;
            obj.RefreshToken = tokenStore.readToken();
        end

        function isLoggedIn = get.IsLoggedIn(obj)
            isLoggedIn = (obj.RefreshToken ~= "");
        end

        function loginWithBrowser(obj, timeout)
        % loginWithBrowser - Sign in with the authorization code flow and PKCE
        %
        %   loginWithBrowser(authenticator, timeout) opens the sign-in page
        %   of the Microsoft identity platform in the system browser and
        %   waits up to the duration timeout for the browser to be
        %   redirected to a port on localhost that this method listens on.
        %
        %   The app registration needs the redirect URI "http://localhost"
        %   on the platform "Mobile and desktop applications". The
        %   identity platform ignores the port when it compares a
        %   localhost redirect URI with the registered one.

            arguments
                obj
                timeout (1,1) duration
            end

            listener = onedrive.internal.LoopbackRedirectListener();
            cleanup = onCleanup(@() delete(listener));

            redirectUri = "http://localhost:" + listener.Port;
            codeVerifier = onedrive.internal.createCodeVerifier();
            state = onedrive.internal.createRandomHexString();
            authorizationUrl = obj.createAuthorizationUrl(redirectUri, codeVerifier, state);

            fprintf("Opening the Microsoft sign-in page in the browser. " ...
                + "If it does not open, go to:\n%s\n", authorizationUrl);
            obj.BrowserFcn(authorizationUrl);

            redirect = listener.waitForRedirect(timeout);

            if redirect.Error ~= ""
                error("onedrive:Login:AuthorizationFailed", ...
                    "The sign-in failed (%s): %s", redirect.Error, redirect.ErrorDescription)
            end
            if redirect.State ~= state
                error("onedrive:Login:StateMismatch", ...
                    "The redirect to localhost did not come from the sign-in that " ...
                    + "this login started. Call login again.")
            end

            response = obj.postForm("token", ...
                "client_id", obj.ClientId, ...
                "grant_type", "authorization_code", ...
                "code", redirect.Code, ...
                "redirect_uri", redirectUri, ...
                "code_verifier", codeVerifier);
            throwIfTokenRequestFailed(response)
            obj.keepTokens(response.Body.Data)
        end

        function loginWithDeviceCode(obj)
        % loginWithDeviceCode - Sign in with the device code flow
        %
        %   loginWithDeviceCode(authenticator) prints a URL and a code. It
        %   returns when the user has opened the URL in a browser on any
        %   device, entered the code and signed in.
        %
        %   The app registration needs "Allow public client flows" set to
        %   "Yes".

            response = obj.postForm("devicecode", ...
                "client_id", obj.ClientId, ...
                "scope", join(obj.Scopes, " "));
            throwIfTokenRequestFailed(response)
            deviceAuthorization = response.Body.Data;

            fprintf("%s\n", deviceAuthorization.message);

            deadline = datetime("now") + seconds(deviceAuthorization.expires_in);
            isPending = true;

            while isPending && datetime("now") < deadline
                obj.PauseFcn(deviceAuthorization.interval);
                response = obj.postForm("token", ...
                    "grant_type", "urn:ietf:params:oauth:grant-type:device_code", ...
                    "client_id", obj.ClientId, ...
                    "device_code", deviceAuthorization.device_code);
                isPending = isAuthorizationPending(response);
            end

            if isPending
                error("onedrive:Login:Timeout", ...
                    "The code expired before the sign-in was completed. Call login again.")
            end
            throwIfTokenRequestFailed(response)
            obj.keepTokens(response.Body.Data)
        end

        function logout(obj)
        % logout - Forget the tokens and remove the refresh token from the token store
            obj.RefreshToken = "";
            obj.AccessToken = "";
            obj.AccessTokenExpiry = NaT;
            obj.TokenStore.removeToken();
        end

        function accessToken = getAccessToken(obj)
        % getAccessToken - Return an access token that is valid for at least a minute
        %
        %   accessToken = getAccessToken(authenticator) returns the current
        %   access token. If there is none, or it expires within a minute,
        %   the refresh token is redeemed for a new one first.
        %
        %   Errors:
        %       onedrive:Login:NotLoggedIn  - There is no refresh token.
        %       onedrive:Login:LoginExpired - The token endpoint no longer
        %           accepts the refresh token. The tokens are forgotten.

            if ~obj.IsLoggedIn
                error("onedrive:Login:NotLoggedIn", ...
                    "Not logged in to OneDrive. Call login first.")
            end

            isUsable = datetime("now") < (obj.AccessTokenExpiry - obj.ExpiryMargin);
            if ~isUsable
                obj.redeemRefreshToken()
            end
            accessToken = obj.AccessToken;
        end
    end

    methods (Access = private)
        function redeemRefreshToken(obj)
            response = obj.postForm("token", ...
                "client_id", obj.ClientId, ...
                "grant_type", "refresh_token", ...
                "refresh_token", obj.RefreshToken);

            if hasErrorCode(response, "invalid_grant")
                obj.logout()
                error("onedrive:Login:LoginExpired", ...
                    "The stored OneDrive login is no longer valid. Call login again. " ...
                    + "The token endpoint answered: %s", response.Body.Data.error_description)
            end
            throwIfTokenRequestFailed(response)
            obj.keepTokens(response.Body.Data)
        end

        function keepTokens(obj, tokenResponse)
        % keepTokens - Keep the tokens of a successful response of the token endpoint
            obj.AccessToken = tokenResponse.access_token;
            obj.AccessTokenExpiry = datetime("now") + seconds(tokenResponse.expires_in);

            % Every response has a new refresh token, which replaces the
            % one that was redeemed
            obj.RefreshToken = tokenResponse.refresh_token;
            obj.TokenStore.writeToken(obj.RefreshToken);
        end

        function authorizationUrl = createAuthorizationUrl(obj, redirectUri, codeVerifier, state)
            parameters = [ ...
                "client_id", obj.ClientId; ...
                "response_type", "code"; ...
                "redirect_uri", redirectUri; ...
                "response_mode", "query"; ...
                "scope", join(obj.Scopes, " "); ...
                "state", state; ...
                "code_challenge", onedrive.internal.computeCodeChallenge(codeVerifier); ...
                "code_challenge_method", "S256"; ...
                "prompt", "select_account"];

            encodedValues = arrayfun(@onedrive.internal.percentEncode, parameters(:, 2));
            query = join(parameters(:, 1) + "=" + encodedValues, "&");

            authorizationUrl = obj.getEndpointUrl("authorize") + "?" + query;
        end

        function response = postForm(obj, endpointName, varargin)
        % postForm - Post name-value pairs as a form to an OAuth endpoint of the tenant
            form = string(matlab.net.QueryParameter(varargin{:}));

            request = matlab.net.http.RequestMessage( ...
                matlab.net.http.RequestMethod.POST, ...
                matlab.net.http.field.ContentTypeField("application/x-www-form-urlencoded"), ...
                matlab.net.http.MessageBody(form));

            response = obj.HttpClient.send(request, obj.getEndpointUrl(endpointName));
        end

        function endpointUrl = getEndpointUrl(obj, endpointName)
            endpointUrl = obj.Authority + "/" + obj.TenantId + "/oauth2/v2.0/" + endpointName;
        end
    end
end

function throwIfTokenRequestFailed(response)
% throwIfTokenRequestFailed - Throw an error for an error response of an OAuth endpoint
    if response.StatusCode ~= matlab.net.http.StatusCode.OK
        body = response.Body.Data;
        if isstruct(body) && isfield(body, "error")
            error("onedrive:Login:TokenRequestFailed", ...
                "The Microsoft identity platform refused the request (%s): %s", ...
                body.error, body.error_description)
        else
            error("onedrive:Login:TokenRequestFailed", ...
                "The Microsoft identity platform answered with HTTP status %d (%s).", ...
                double(response.StatusCode), getReasonPhrase(response.StatusCode))
        end
    end
end

function isPending = isAuthorizationPending(response)
% isAuthorizationPending - True if the user has not finished the device code sign-in
    isPending = hasErrorCode(response, "authorization_pending");
end

function tf = hasErrorCode(response, errorCode)
% hasErrorCode - True if the response is an OAuth error response with the given error code
    body = response.Body.Data;
    tf = response.StatusCode ~= matlab.net.http.StatusCode.OK ...
        && isstruct(body) && isfield(body, "error") ...
        && string(body.error) == errorCode;
end
