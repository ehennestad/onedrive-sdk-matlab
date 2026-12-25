classdef InternalFunctionsTest < matlab.unittest.TestCase
% InternalFunctionsTest - Tests for the functions in onedrive.internal

    methods (Test)
        function codeChallengeMatchesRfc7636Example(testCase)
            % Appendix B of RFC 7636
            codeVerifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";

            codeChallenge = onedrive.internal.computeCodeChallenge(codeVerifier);

            testCase.verifyEqual(codeChallenge, "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        end

        function codeVerifierHasAllowedLengthAndCharacters(testCase)
            firstVerifier = onedrive.internal.createCodeVerifier();
            secondVerifier = onedrive.internal.createCodeVerifier();

            testCase.verifyMatches(firstVerifier, "^[0-9a-f]{64}$")
            testCase.verifyNotEqual(firstVerifier, secondVerifier)
        end

        function percentEncodeKeepsUnreservedCharacters(testCase)
            text = "AZaz09-._~";
            testCase.verifyEqual(onedrive.internal.percentEncode(text), text)
        end

        function percentEncodeEncodesOtherCharacters(testCase)
            testCase.verifyEqual(onedrive.internal.percentEncode("Files.ReadWrite offline_access"), ...
                "Files.ReadWrite%20offline_access")
            testCase.verifyEqual(onedrive.internal.percentEncode("http://localhost:51234"), ...
                "http%3A%2F%2Flocalhost%3A51234")
            testCase.verifyEqual(onedrive.internal.percentEncode("a+b&c=d"), "a%2Bb%26c%3Dd")
            testCase.verifyEqual(onedrive.internal.percentEncode("blå"), "bl%C3%A5")
        end

        function redirectRequestWithCodeIsParsed(testCase)
            redirect = onedrive.internal.parseRedirectRequest( ...
                "GET /?code=0.AXo%2Fabc-_.def&state=1234abcd&session_state=5678 HTTP/1.1");

            testCase.verifyEqual(redirect.Code, "0.AXo/abc-_.def")
            testCase.verifyEqual(redirect.State, "1234abcd")
            testCase.verifyEqual(redirect.Error, "")
            testCase.verifyEqual(redirect.ErrorDescription, "")
        end

        function redirectRequestWithErrorIsParsed(testCase)
            redirect = onedrive.internal.parseRedirectRequest( ...
                "GET /?error=access_denied&error_description=The+user%20denied+access&state=1234abcd HTTP/1.1");

            testCase.verifyEqual(redirect.Code, "")
            testCase.verifyEqual(redirect.State, "1234abcd")
            testCase.verifyEqual(redirect.Error, "access_denied")
            testCase.verifyEqual(redirect.ErrorDescription, "The user denied access")
        end

        function requestWithoutAuthorizationResultGivesEmptyFields(testCase)
            emptyRedirect = struct("Code", "", "State", "", "Error", "", "ErrorDescription", "");

            testCase.verifyEqual( ...
                onedrive.internal.parseRedirectRequest("GET /favicon.ico HTTP/1.1"), emptyRedirect)
            testCase.verifyEqual( ...
                onedrive.internal.parseRedirectRequest(""), emptyRedirect)
        end

        function driveItemTimestampWithFractionOfSecondIsParsed(testCase)
            driveItem = struct( ...
                "id", "id-1", ...
                "name", "a.tif", ...
                "size", 5e9, ...
                "lastModifiedDateTime", "2017-07-21T23:11:39.557Z", ...
                "webUrl", "https://tenant-my.sharepoint.com/a.tif");

            items = onedrive.internal.driveItemsToTable({driveItem});

            testCase.verifyEqual(items.LastModified, ...
                datetime(2017, 7, 21, 23, 11, 39, TimeZone="UTC"))
            testCase.verifyEqual(items.Size, 5e9)
        end

        function responseWithoutErrorStatusIsAccepted(testCase)
            for statusCode = [200 201 202 302]
                response = matlab.net.http.ResponseMessage( ...
                    matlab.net.http.StatusLine("HTTP/1.1", matlab.net.http.StatusCode(statusCode)), ...
                    [], matlab.net.http.MessageBody());
                testCase.verifyWarningFree( ...
                    @() onedrive.internal.throwIfRequestFailed(response, "Testing"))
            end
        end

        function errorResponseWithoutGraphErrorNamesTheStatus(testCase)
            response = matlab.net.http.ResponseMessage( ...
                matlab.net.http.StatusLine("HTTP/1.1", matlab.net.http.StatusCode(503)), ...
                matlab.net.http.field.ContentTypeField("text/html"), ...
                matlab.net.http.MessageBody("<html>Service Unavailable</html>"));

            try
                onedrive.internal.throwIfRequestFailed(response, "Listing the folder /Data")
                testCase.verifyFail("An error was expected.")
            catch exception
                testCase.verifyEqual(exception.identifier, 'onedrive:Graph:RequestFailed')
                testCase.verifySubstring(exception.message, "Listing the folder /Data failed")
                testCase.verifySubstring(exception.message, "503")
            end
        end
    end
end
