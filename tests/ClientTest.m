classdef ClientTest < matlab.unittest.TestCase
% ClientTest - Tests for the Microsoft Graph requests of onedrive.Client
%
%   The responses of Microsoft Graph are queued in a FakeHttpClient. Their
%   JSON follows the examples of the driveItem API pages:
%   https://learn.microsoft.com/en-us/graph/api/driveitem-list-children
%   https://learn.microsoft.com/en-us/graph/api/driveitem-get-content
%   https://learn.microsoft.com/en-us/graph/api/driveitem-put-content
%   https://learn.microsoft.com/en-us/graph/api/driveitem-createuploadsession

    properties (Constant)
        DriveUrl = "https://graph.microsoft.com/v1.0/me/drive"
        SelectQuery = "?$select=id,name,size,lastModifiedDateTime,folder,webUrl"
        UploadUrl = "https://tenant-my.sharepoint.com/personal/user/_api/v2.0" ...
            + "/drive/items/01ABC/uploadSession?guid=1234&tempauth=abcd"
        SmallestFragmentSize = 327680
    end

    properties
        HttpClient
        Client
        LocalFolder (1,1) string
    end

    methods (TestMethodSetup)
        function createLoggedInClient(testCase)
            testCase.HttpClient = FakeHttpClient();
            testCase.Client = onedrive.Client( ...
                ClientId="test-client-id", TenantId="test-tenant", TokenStorage="memory");
            testCase.Client.HttpClient = testCase.HttpClient;
            testCase.Client.Authenticator = onedrive.internal.Authenticator( ...
                "test-client-id", "test-tenant", ["Files.ReadWrite", "offline_access"], ...
                testCase.HttpClient, onedrive.internal.MemoryTokenStore("stored-refresh-token"));

            % Redeem the refresh token now, so that the tests see only the
            % requests to Microsoft Graph
            testCase.HttpClient.queueJsonResponse(200, ...
                "{""token_type"": ""Bearer"", ""expires_in"": 3600, " ...
                + """access_token"": ""access-token-1"", ""refresh_token"": ""refresh-token-1""}")
            testCase.Client.Authenticator.getAccessToken();
            testCase.HttpClient.forgetRequests()
        end

        function createLocalFolder(testCase)
            fixture = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.LocalFolder = fixture.Folder;
        end
    end

    methods (Test)
        function clientWithoutLoginCannotSendRequests(testCase)
            client = onedrive.Client( ...
                ClientId="test-client-id", TenantId="test-tenant", TokenStorage="memory");

            testCase.verifyFalse(client.IsLoggedIn)
            testCase.verifyError(@() client.listFolder(), "onedrive:Login:NotLoggedIn")
        end

        function listFolderReturnsTableOfRootItems(testCase)
            testCase.HttpClient.queueJsonResponse(200, join([ ...
                "{""value"": [", ...
                createFolderJson("Recordings", 3), ",", ...
                createFileJson("notes.txt", 1234), ...
                "]}"]))

            items = testCase.Client.listFolder();

            testCase.verifyEqual(testCase.HttpClient.Uris.EncodedURI, ...
                testCase.DriveUrl + "/root/children" + testCase.SelectQuery)
            testCase.verifyEqual(testCase.HttpClient.Requests.Method, ...
                matlab.net.http.RequestMethod.GET)
            testCase.verifyEqual(getAuthorization(testCase.HttpClient.Requests), ...
                "Bearer access-token-1")

            testCase.verifyEqual(items.Properties.VariableNames, ...
                {'Name', 'IsFolder', 'Size', 'LastModified', 'Id', 'WebUrl'})
            testCase.verifyEqual(items.Name, ["Recordings"; "notes.txt"])
            testCase.verifyEqual(items.IsFolder, [true; false])
            testCase.verifyEqual(items.Size, [3; 1234])
            testCase.verifyEqual(items.LastModified(2), ...
                datetime(2026, 12, 1, 12, 34, 56, TimeZone="UTC"))
            testCase.verifyEqual(items.Id, ["id-of-Recordings"; "id-of-notes.txt"])
            testCase.verifyEqual(items.WebUrl(2), "https://tenant-my.sharepoint.com/notes.txt")
        end

        function listFolderEncodesFolderPath(testCase)
            testCase.HttpClient.queueJsonResponse(200, "{""value"": []}")

            testCase.Client.listFolder("/My Folder/blåbær/");

            testCase.verifyEqual(testCase.HttpClient.Uris.EncodedURI, ...
                testCase.DriveUrl + "/root:/My%20Folder/bl%C3%A5b%C3%A6r:/children" ...
                + testCase.SelectQuery)
        end

        function listFolderOfEmptyFolderReturnsEmptyTable(testCase)
            testCase.HttpClient.queueJsonResponse(200, "{""value"": []}")

            items = testCase.Client.listFolder("/Empty");

            testCase.verifySize(items, [0 6])
            testCase.verifyClass(items.Name, "string")
            testCase.verifyClass(items.LastModified, "datetime")
        end

        function listFolderWithOnlyFilesReturnsOneRowPerFile(testCase)
            % jsondecode returns a struct array for items with equal properties
            testCase.HttpClient.queueJsonResponse(200, join([ ...
                "{""value"": [", ...
                createFileJson("a.tif", 10), ",", ...
                createFileJson("b.tif", 20), ...
                "]}"]))

            items = testCase.Client.listFolder("/Data");

            testCase.verifyEqual(items.Name, ["a.tif"; "b.tif"])
            testCase.verifyEqual(items.IsFolder, [false; false])
        end

        function listFolderFollowsNextLink(testCase)
            nextLink = testCase.DriveUrl + "/root/children?$select=id&$skiptoken=UGFnZWQ9VFJVRQ";
            testCase.HttpClient.queueJsonResponse(200, join([ ...
                "{""@odata.nextLink"": """ + nextLink + """,", ...
                """value"": [", createFileJson("a.tif", 10), "]}"]))
            testCase.HttpClient.queueJsonResponse(200, join([ ...
                "{""value"": [", createFolderJson("B", 0), "]}"]))

            items = testCase.Client.listFolder();

            testCase.verifyEqual(items.Name, ["a.tif"; "B"])
            testCase.verifyEqual(testCase.HttpClient.Uris(2).EncodedURI, nextLink)
            testCase.verifyEqual(getAuthorization(testCase.HttpClient.Requests(2)), ...
                "Bearer access-token-1")
        end

        function graphErrorIsThrownWithItsCode(testCase)
            testCase.HttpClient.queueJsonResponse(404, createGraphErrorJson("itemNotFound"))

            testCase.verifyError(@() testCase.Client.listFolder("/Missing"), ...
                "onedrive:Graph:itemNotFound")
        end

        function downloadFileFollowsRedirectWithoutAccessToken(testCase)
            downloadUrl = "https://tenant-my.sharepoint.com/personal/user/_layouts/15" ...
                + "/download.aspx?UniqueId=1234&tempauth=abcd";
            content = uint8([0 1 2 253 254 255]);
            testCase.HttpClient.queueResponse(302, ...
                matlab.net.http.HeaderField("Location", downloadUrl))
            testCase.HttpClient.queueFileResponse(content)

            localFilePath = testCase.Client.downloadFile("/Data/my file.bin", testCase.LocalFolder);

            testCase.verifyEqual(localFilePath, fullfile(testCase.LocalFolder, "my file.bin"))
            testCase.verifyEqual(readBytes(localFilePath), content)
            testCase.verifyFalse(isfile(localFilePath + ".part"))

            requests = testCase.HttpClient.Requests;
            testCase.verifyEqual(testCase.HttpClient.Uris(1).EncodedURI, ...
                testCase.DriveUrl + "/root:/Data/my%20file.bin:/content")
            testCase.verifyEqual(getAuthorization(requests(1)), "Bearer access-token-1")
            testCase.verifyEqual(testCase.HttpClient.Options(1).MaxRedirects, 0)

            testCase.verifyEqual(testCase.HttpClient.Uris(2).EncodedURI, downloadUrl)
            testCase.verifyEmpty(requests(2).getFields("Authorization"), ...
                "The access token must not be sent to the download URL.")
        end

        function downloadFileKeepsExistingLocalFile(testCase)
            localFilePath = fullfile(testCase.LocalFolder, "a.bin");
            writeBytes(localFilePath, uint8([1 2 3]))

            testCase.verifyError( ...
                @() testCase.Client.downloadFile("/Data/a.bin", testCase.LocalFolder), ...
                "onedrive:Client:FileExists")

            testCase.verifyEqual(readBytes(localFilePath), uint8([1 2 3]))
            testCase.verifyEmpty(testCase.HttpClient.Requests)
        end

        function downloadFileReplacesExistingLocalFileOnRequest(testCase)
            localFilePath = fullfile(testCase.LocalFolder, "a.bin");
            writeBytes(localFilePath, uint8([1 2 3]))
            testCase.HttpClient.queueResponse(302, ...
                matlab.net.http.HeaderField("Location", "https://download.example/a"))
            testCase.HttpClient.queueFileResponse(uint8([9 8 7 6]))

            testCase.Client.downloadFile("/Data/a.bin", testCase.LocalFolder, Overwrite=true);

            testCase.verifyEqual(readBytes(localFilePath), uint8([9 8 7 6]))
        end

        function failedDownloadLeavesNoLocalFile(testCase)
            testCase.HttpClient.queueResponse(302, ...
                matlab.net.http.HeaderField("Location", "https://download.example/a"))
            testCase.HttpClient.queueResponse(404)

            testCase.verifyError( ...
                @() testCase.Client.downloadFile("/Data/a.bin", testCase.LocalFolder), ...
                "onedrive:Graph:RequestFailed")

            testCase.verifyEmpty(dir(fullfile(testCase.LocalFolder, "a.bin*")))
        end

        function uploadFileSendsSmallFileInOneRequest(testCase)
            content = uint8([0 1 2 253 254 255]);
            localFilePath = fullfile(testCase.LocalFolder, "local.bin");
            writeBytes(localFilePath, content)
            testCase.HttpClient.queueJsonResponse(201, createFileJson("remote.bin", numel(content)))

            driveItem = testCase.Client.uploadFile(localFilePath, "/Data/remote.bin");

            request = testCase.HttpClient.Requests;
            testCase.verifyEqual(request.Method, matlab.net.http.RequestMethod.PUT)
            testCase.verifyEqual(testCase.HttpClient.Uris.EncodedURI, testCase.DriveUrl ...
                + "/root:/Data/remote.bin:/content?@microsoft.graph.conflictBehavior=fail")
            testCase.verifyEqual(getAuthorization(request), "Bearer access-token-1")
            testCase.verifyEqual(string(request.getFields("Content-Type").Value), "text/plain")
            testCase.verifyEqual(request.Body.Payload, content)

            testCase.verifyEqual(driveItem.name, 'remote.bin')
            testCase.verifyEqual(driveItem.size, numel(content))
        end

        function uploadFileSendsEmptyFileWithoutWarning(testCase)
            localFilePath = fullfile(testCase.LocalFolder, "empty.txt");
            writeBytes(localFilePath, uint8.empty(1, 0))
            testCase.HttpClient.queueJsonResponse(201, createFileJson("empty.txt", 0))

            testCase.verifyWarningFree( ...
                @() testCase.Client.uploadFile(localFilePath, "/Data/empty.txt"))

            testCase.verifyEmpty(testCase.HttpClient.Requests.Body.Payload)
        end

        function uploadFilePassesConflictBehavior(testCase)
            localFilePath = fullfile(testCase.LocalFolder, "local.bin");
            writeBytes(localFilePath, uint8(1:10))
            testCase.HttpClient.queueJsonResponse(201, createFileJson("remote.bin", 10))

            testCase.Client.uploadFile(localFilePath, "/remote.bin", ConflictBehavior="replace");

            testCase.verifyEqual(testCase.HttpClient.Uris.EncodedURI, testCase.DriveUrl ...
                + "/root:/remote.bin:/content?@microsoft.graph.conflictBehavior=replace")
        end

        function uploadFileSendsLargeFileInFragments(testCase)
            testCase.Client.FragmentSize = testCase.SmallestFragmentSize;
            fileSize = 2 * testCase.SmallestFragmentSize + 1000;
            content = uint8(mod(0:fileSize-1, 251));
            localFilePath = fullfile(testCase.LocalFolder, "large.bin");
            writeBytes(localFilePath, content)

            testCase.HttpClient.queueJsonResponse(200, join([ ...
                "{""uploadUrl"": """ + testCase.UploadUrl + """,", ...
                """expirationDateTime"": ""2026-12-26T09:21:55.523Z""}"]))
            testCase.HttpClient.queueJsonResponse(202, createFragmentAcceptedJson("327680-"))
            testCase.HttpClient.queueJsonResponse(202, createFragmentAcceptedJson("655360-"))
            testCase.HttpClient.queueJsonResponse(201, createFileJson("large.bin", fileSize))

            driveItem = testCase.Client.uploadFile( ...
                localFilePath, "/Data/large.bin", ConflictBehavior="rename");

            requests = testCase.HttpClient.Requests;
            uris = string({testCase.HttpClient.Uris.EncodedURI});
            testCase.assertNumElements(requests, 4)

            testCase.verifyEqual(requests(1).Method, matlab.net.http.RequestMethod.POST)
            testCase.verifyEqual(uris(1), ...
                testCase.DriveUrl + "/root:/Data/large.bin:/createUploadSession")
            testCase.verifyEqual(getAuthorization(requests(1)), "Bearer access-token-1")
            testCase.verifyEqual(native2unicode(requests(1).Body.Payload, "UTF-8"), ...
                '{"item":{"@microsoft.graph.conflictBehavior":"rename"}}')

            fragmentRequests = requests(2:4);
            testCase.verifyEqual(uris(2:4), repmat(testCase.UploadUrl, 1, 3))
            testCase.verifyEqual([fragmentRequests.Method], ...
                repmat(matlab.net.http.RequestMethod.PUT, 1, 3))
            testCase.verifyEqual( ...
                arrayfun(@(request) string(request.getFields("Content-Range").Value), fragmentRequests), ...
                ["bytes 0-327679/656360", "bytes 327680-655359/656360", "bytes 655360-656359/656360"])
            fragments = arrayfun(@(request) request.Body.Payload, fragmentRequests, ...
                UniformOutput=false);
            testCase.verifyEqual([fragments{:}], content, ...
                "The fragments must add up to the content of the file.")
            for request = fragmentRequests
                testCase.verifyEmpty(request.getFields("Authorization"), ...
                    "The access token must not be sent to the upload URL.")
            end

            testCase.verifyEqual(driveItem.name, 'large.bin')
        end

        function uploadFileStopsAtRejectedFragment(testCase)
            testCase.Client.FragmentSize = testCase.SmallestFragmentSize;
            localFilePath = fullfile(testCase.LocalFolder, "large.bin");
            writeBytes(localFilePath, zeros(1, 2 * testCase.SmallestFragmentSize, "uint8"))

            testCase.HttpClient.queueJsonResponse(200, join([ ...
                "{""uploadUrl"": """ + testCase.UploadUrl + """,", ...
                """expirationDateTime"": ""2026-12-26T09:21:55.523Z""}"]))
            testCase.HttpClient.queueJsonResponse(202, createFragmentAcceptedJson("327680-"))
            testCase.HttpClient.queueJsonResponse(409, createGraphErrorJson("nameAlreadyExists"))

            testCase.verifyError( ...
                @() testCase.Client.uploadFile(localFilePath, "/Data/large.bin"), ...
                "onedrive:Graph:nameAlreadyExists")
        end

        function fragmentSizeMustBeMultipleOf320KiB(testCase)
            testCase.verifyError(@() setFragmentSize(testCase.Client, 1000000), ...
                "onedrive:Client:InvalidFragmentSize")
            testCase.verifyError(@() setFragmentSize(testCase.Client, 192 * 327680), ...
                "onedrive:Client:InvalidFragmentSize")

            testCase.Client.FragmentSize = 191 * 327680;
            testCase.verifyEqual(testCase.Client.FragmentSize, 191 * 327680)
        end
    end
end

function setFragmentSize(client, fragmentSize)
    client.FragmentSize = fragmentSize;
end

function authorization = getAuthorization(request)
    authorization = string(request.getFields("Authorization").Value);
end

function jsonText = createFileJson(name, sizeInBytes)
    jsonText = jsonencode(struct( ...
        "id", "id-of-" + name, ...
        "name", name, ...
        "size", sizeInBytes, ...
        "lastModifiedDateTime", "2026-12-01T12:34:56Z", ...
        "webUrl", "https://tenant-my.sharepoint.com/" + name));
end

function jsonText = createFolderJson(name, childCount)
    jsonText = jsonencode(struct( ...
        "id", "id-of-" + name, ...
        "name", name, ...
        "size", childCount, ...
        "lastModifiedDateTime", "2026-11-30T08:00:00Z", ...
        "webUrl", "https://tenant-my.sharepoint.com/" + name, ...
        "folder", struct("childCount", childCount)));
end

function jsonText = createGraphErrorJson(errorCode)
% createGraphErrorJson - Error response of Microsoft Graph
%
%   The fields are those of a response observed from
%   https://graph.microsoft.com/v1.0/me/drive/root/children
    jsonText = jsonencode(struct("error", struct( ...
        "code", errorCode, ...
        "message", "Description of " + errorCode + ".", ...
        "innerError", struct( ...
            "date", "2026-12-25T11:49:11", ...
            "request_id", "00000000-0000-0000-0000-000000000000", ...
            "client_request_id", "00000000-0000-0000-0000-000000000000"))));
end

function jsonText = createFragmentAcceptedJson(nextExpectedRange)
    % jsonencode writes a scalar cell as a JSON array with one element
    jsonText = jsonencode(struct( ...
        "expirationDateTime", "2026-12-26T09:21:55.523Z", ...
        "nextExpectedRanges", {{nextExpectedRange}}));
end

function writeBytes(filePath, bytes)
    fileId = fopen(filePath, "w");
    fwrite(fileId, bytes, "uint8");
    fclose(fileId);
end

function bytes = readBytes(filePath)
    fileId = fopen(filePath, "r");
    bytes = fread(fileId, Inf, "*uint8")';
    fclose(fileId);
end
