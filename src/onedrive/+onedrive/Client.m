classdef Client < handle
% Client - Log in to OneDrive and list, download and upload files
%
%   client = onedrive.Client() creates a client for the signed-in user's
%   OneDrive, using the app registration saved with
%   onedrive.setAppRegistration.
%
%   client = onedrive.Client(Name=Value) sets options:
%
%       ClientId     - Application (client) ID of a Microsoft Entra app
%                      registration. Default: the saved one.
%       TenantId     - Tenant to sign in to: the Directory (tenant) ID of
%                      the app registration, a domain name of the tenant,
%                      or "organizations", "common" or "consumers".
%                      Default: the saved one, or "organizations".
%       TokenStorage - Where the refresh token of a login is kept:
%                      "vault"  - the MATLAB vault, which is encrypted and
%                                 persists between MATLAB sessions.
%                                 Requires R2026a or later.
%                      "memory" - in this object only. Every new client
%                                 needs a login.
%                      Default: "vault" in R2026a and later, else "memory".
%
%   Client methods:
%       login        - Sign in to a Microsoft account
%       logout       - Forget the login
%       listFolder   - List the files and folders in a folder
%       downloadFile - Download a file to a local folder
%       uploadFile   - Upload a local file
%
%   Paths in OneDrive are relative to the root of the drive and use "/" as
%   separator, for example "/Documents/recording.tif". The leading "/" is
%   optional and "/" is the root folder.
%
%   Example:
%       client = onedrive.Client();
%       client.login()
%       items = client.listFolder("/Documents")
%       client.downloadFile("/Documents/notes.txt", tempdir)
%       client.uploadFile("results.mat", "/Documents/results.mat")
%
%   The app registration needs the delegated Microsoft Graph permission
%   Files.ReadWrite. The requests follow the driveItem API of Microsoft
%   Graph v1.0: https://learn.microsoft.com/en-us/graph/api/resources/driveitem
%
%   See also onedrive.setAppRegistration

    properties (SetAccess = immutable)
        % ClientId - Application (client) ID of the app registration
        ClientId (1,1) string

        % TenantId - Tenant that a login signs in to
        TenantId (1,1) string
    end

    properties
        % FragmentSize - Largest number of bytes that one upload request carries
        %   A file up to this size is uploaded in one request, a larger
        %   file in fragments of this size. Microsoft Graph requires a
        %   multiple of 327680 bytes (320 KiB) below 60 MiB.
        %   Default: 10 MiB.
        FragmentSize (1,1) double {mustBeFragmentSize} = 32 * 327680
    end

    properties (Dependent, SetAccess = private)
        % IsLoggedIn - True if the client has the refresh token of a login
        IsLoggedIn (1,1) logical
    end

    properties (Access = {?onedrive.Client, ?matlab.unittest.TestCase})
        HttpClient onedrive.internal.HttpClient {mustBeScalarOrEmpty}
        Authenticator onedrive.internal.Authenticator {mustBeScalarOrEmpty}
    end

    properties (Constant, Access = private)
        DriveUrl = "https://graph.microsoft.com/v1.0/me/drive"

        % Files.ReadWrite covers the files of the signed-in user.
        % offline_access makes the token endpoint return a refresh token.
        Scopes = ["Files.ReadWrite", "offline_access"]

        % driveItem properties that listFolder requests
        ListedProperties = "id,name,size,lastModifiedDateTime,folder,webUrl"
    end

    methods
        function obj = Client(options)
            arguments
                options.ClientId (1,1) string {mustBeNonzeroLengthText} = getSavedClientId()
                options.TenantId (1,1) string {mustBeNonzeroLengthText} = getSavedTenantId()
                options.TokenStorage (1,1) string ...
                    {mustBeMember(options.TokenStorage, ["vault", "memory"])} = getDefaultTokenStorage()
            end

            obj.ClientId = options.ClientId;
            obj.TenantId = options.TenantId;
            obj.HttpClient = onedrive.internal.HttpClient();

            if options.TokenStorage == "vault"
                if ~isVaultWritable()
                    error("onedrive:Client:VaultUnavailable", ...
                        "TokenStorage ""vault"" requires MATLAB R2026a or later. " ...
                        + "Use TokenStorage=""memory"".")
                end
                secretName = "OneDriveSdkRefreshToken_" + replace(obj.ClientId, "-", "_");
                tokenStore = onedrive.internal.VaultTokenStore(secretName);
            else
                tokenStore = onedrive.internal.MemoryTokenStore();
            end

            obj.Authenticator = onedrive.internal.Authenticator( ...
                obj.ClientId, obj.TenantId, obj.Scopes, obj.HttpClient, tokenStore);
        end

        function isLoggedIn = get.IsLoggedIn(obj)
            isLoggedIn = obj.Authenticator.IsLoggedIn;
        end

        function login(obj, options)
        % login - Sign in to a Microsoft account
        %
        %   login(client) opens the Microsoft sign-in page in the system
        %   browser and returns when the sign-in is completed. The app
        %   registration needs the redirect URI "http://localhost" on the
        %   platform "Mobile and desktop applications".
        %
        %   login(client, Method="devicecode") prints a URL and a code, and
        %   returns when the code has been entered at that URL in a browser
        %   on any device. Use it on a computer without a browser. The app
        %   registration needs "Allow public client flows" set to "Yes".
        %
        %   login(client, Timeout=timeout) waits up to the duration timeout
        %   for the sign-in in the browser. Default: 5 minutes. The device
        %   code method waits until the code expires instead, a time that
        %   the Microsoft identity platform sets.
        %
        %   The refresh token of the login is kept as the TokenStorage
        %   option of the client says, and later calls get access tokens
        %   with it without a new sign-in.

            arguments
                obj
                options.Method (1,1) string ...
                    {mustBeMember(options.Method, ["browser", "devicecode"])} = "browser"
                options.Timeout (1,1) duration = minutes(5)
            end

            if options.Method == "browser"
                obj.Authenticator.loginWithBrowser(options.Timeout)
            else
                obj.Authenticator.loginWithDeviceCode()
            end
        end

        function logout(obj)
        % logout - Forget the login
        %
        %   logout(client) removes the access token from the client and the
        %   refresh token from the token storage. The sign-in session in
        %   the browser is not ended.

            obj.Authenticator.logout()
        end

        function items = listFolder(obj, folderPath)
        % listFolder - List the files and folders in a folder
        %
        %   items = listFolder(client) lists the root folder of the drive.
        %
        %   items = listFolder(client, folderPath) lists the folder at
        %   folderPath, for example "/Documents/Data".
        %
        %   items is a table with one row per file or folder and the
        %   variables Name, IsFolder, Size (bytes), LastModified (datetime
        %   in UTC), Id and WebUrl. Subfolders are not listed recursively.

            arguments
                obj
                folderPath (1,1) string = "/"
            end

            action = "Listing the folder " + folderPath;
            uri = obj.getItemUri(folderPath, "children");
            uri.Query = matlab.net.QueryParameter("$select", obj.ListedProperties);
            request = matlab.net.http.RequestMessage(matlab.net.http.RequestMethod.GET);

            % Graph returns a long list in pages and gives the URL of the
            % next page in "@odata.nextLink", which jsondecode names
            % x_odata_nextLink
            pages = {};
            hasNextPage = true;
            while hasNextPage
                response = obj.sendToGraph(request, uri, action);
                page = response.Body.Data;
                pages{end+1} = toCellColumn(page.value); %#ok<AGROW> The number of pages is not known in advance

                hasNextPage = isfield(page, "x_odata_nextLink");
                if hasNextPage
                    uri = matlab.net.URI(page.x_odata_nextLink);
                end
            end

            items = onedrive.internal.driveItemsToTable(vertcat(pages{:}));
        end

        function localFilePath = downloadFile(obj, remoteFilePath, targetFolder, options)
        % downloadFile - Download a file to a local folder
        %
        %   localFilePath = downloadFile(client, remoteFilePath) downloads
        %   the file at remoteFilePath to the current folder and returns
        %   the path of the local file. The local file gets the name of the
        %   remote file.
        %
        %   localFilePath = downloadFile(client, remoteFilePath,
        %   targetFolder) downloads to targetFolder, which must exist.
        %
        %   downloadFile(..., Overwrite=true) replaces an existing local
        %   file. By default an existing file is an error with identifier
        %   onedrive:Client:FileExists.
        %
        %   The content is written to "<name>.part" in the target folder
        %   and renamed when the download is complete.

            arguments
                obj
                remoteFilePath (1,1) string {mustBeNonzeroLengthText}
                targetFolder (1,1) string {mustBeFolder} = pwd
                options.Overwrite (1,1) logical = false
            end

            pathSegments = splitRemotePath(remoteFilePath);
            localFilePath = string(fullfile(targetFolder, pathSegments(end)));
            if isfile(localFilePath) && ~options.Overwrite
                error("onedrive:Client:FileExists", ...
                    "The file ""%s"" exists. Set Overwrite to true to replace it.", localFilePath)
            end

            action = "Downloading " + remoteFilePath;
            request = matlab.net.http.RequestMessage(matlab.net.http.RequestMethod.GET);

            % Graph answers with a redirect to a preauthenticated download
            % URL, which takes no Authorization header. The redirect is
            % followed here, so that the access token goes to Graph only.
            noRedirects = matlab.net.http.HTTPOptions("MaxRedirects", 0);
            response = obj.sendToGraph( ...
                request, obj.getItemUri(remoteFilePath, "content"), action, noRedirects);
            downloadUrl = string(response.getFields("Location").Value);

            partialFilePath = localFilePath + ".part";
            cleanup = onCleanup(@() deleteIfFile(partialFilePath));

            response = obj.HttpClient.download(request, downloadUrl, partialFilePath);
            onedrive.internal.throwIfRequestFailed(response, action)

            movefile(partialFilePath, localFilePath, "f");
        end

        function driveItem = uploadFile(obj, localFilePath, remoteFilePath, options)
        % uploadFile - Upload a local file
        %
        %   driveItem = uploadFile(client, localFilePath, remoteFilePath)
        %   uploads the file at localFilePath to remoteFilePath, the path
        %   of the file in OneDrive including its name. driveItem is the
        %   struct that Microsoft Graph returns for the uploaded file, with
        %   fields such as id, name and size.
        %
        %   uploadFile(..., ConflictBehavior=behavior) sets what happens if
        %   remoteFilePath exists:
        %       "fail"    - (default) the upload fails with the error that
        %                   Microsoft Graph reports
        %       "replace" - replace the remote file
        %       "rename"  - upload under a new name that OneDrive chooses.
        %                   driveItem.name holds the name.
        %
        %   A file up to client.FragmentSize bytes is sent in one request,
        %   a larger file in fragments of that size through an upload
        %   session.

            arguments
                obj
                localFilePath (1,1) string {mustBeFile}
                remoteFilePath (1,1) string {mustBeNonzeroLengthText}
                options.ConflictBehavior (1,1) string ...
                    {mustBeMember(options.ConflictBehavior, ["fail", "replace", "rename"])} = "fail"
            end

            fileInfo = dir(localFilePath);
            action = "Uploading to " + remoteFilePath;

            if fileInfo.bytes <= obj.FragmentSize
                driveItem = obj.uploadInOneRequest( ...
                    localFilePath, remoteFilePath, options.ConflictBehavior, action);
            else
                driveItem = obj.uploadInFragments( ...
                    localFilePath, remoteFilePath, options.ConflictBehavior, action);
            end
        end
    end

    methods (Access = private)
        function driveItem = uploadInOneRequest(obj, localFilePath, remoteFilePath, conflictBehavior, action)
        % uploadInOneRequest - Upload a file as the body of one PUT request
        %
        %   https://learn.microsoft.com/en-us/graph/api/driveitem-put-content

            uri = obj.getItemUri(remoteFilePath, "content");
            uri.Query = matlab.net.QueryParameter( ...
                "@microsoft.graph.conflictBehavior", conflictBehavior);

            fileId = fopen(localFilePath, "r");
            closeFile = onCleanup(@() fclose(fileId));
            content = fread(fileId, Inf, "*uint8")';

            % matlab.net.http warns about a PUT request without a body,
            % which is what the upload of an empty file is
            warningState = warning("off", "MATLAB:http:BodyExpectedFor");
            restoreWarning = onCleanup(@() warning(warningState));

            request = matlab.net.http.RequestMessage( ...
                matlab.net.http.RequestMethod.PUT, ...
                matlab.net.http.field.ContentTypeField("text/plain"), ...
                createBody(content));

            response = obj.sendToGraph(request, uri, action);
            driveItem = response.Body.Data;
        end

        function driveItem = uploadInFragments(obj, localFilePath, remoteFilePath, conflictBehavior, action)
        % uploadInFragments - Upload a file in fragments through an upload session
        %
        %   https://learn.microsoft.com/en-us/graph/api/driveitem-createuploadsession

            % A struct field cannot be named "@microsoft.graph.conflictBehavior"
            sessionOptions = struct("item", ...
                containers.Map("@microsoft.graph.conflictBehavior", conflictBehavior));
            request = matlab.net.http.RequestMessage( ...
                matlab.net.http.RequestMethod.POST, ...
                matlab.net.http.field.ContentTypeField("application/json"), ...
                createBody(unicode2native(jsonencode(sessionOptions), "UTF-8")));

            response = obj.sendToGraph( ...
                request, obj.getItemUri(remoteFilePath, "createUploadSession"), action);
            uploadUrl = response.Body.Data.uploadUrl;

            fileInfo = dir(localFilePath);
            fileSize = fileInfo.bytes;
            fileId = fopen(localFilePath, "r");
            closeFile = onCleanup(@() fclose(fileId));

            % The fragments must be sent in order. The response to the last
            % one holds the driveItem of the uploaded file.
            numFragments = ceil(fileSize / obj.FragmentSize);
            for iFragment = 1:numFragments
                fragment = fread(fileId, obj.FragmentSize, "*uint8")';
                firstByte = (iFragment - 1) * obj.FragmentSize;
                lastByte = firstByte + numel(fragment) - 1;
                contentRange = sprintf("bytes %d-%d/%d", firstByte, lastByte, fileSize);

                % The upload URL is preauthenticated. Graph can answer
                % a request to it that has an Authorization header with
                % status 401, so the request is not sent with sendToGraph.
                request = matlab.net.http.RequestMessage( ...
                    matlab.net.http.RequestMethod.PUT, ...
                    matlab.net.http.HeaderField("Content-Range", contentRange), ...
                    createBody(fragment));
                response = obj.HttpClient.send(request, uploadUrl);
                onedrive.internal.throwIfRequestFailed(response, action)
            end

            driveItem = response.Body.Data;
        end

        function response = sendToGraph(obj, request, uri, action, options)
        % sendToGraph - Send a request to Microsoft Graph with the access token
        %
        %   Throws an error that starts with action if the response has an
        %   error status.

            arguments
                obj
                request (1,1) matlab.net.http.RequestMessage
                uri (1,1) matlab.net.URI
                action (1,1) string
                options (1,1) matlab.net.http.HTTPOptions = matlab.net.http.HTTPOptions()
            end

            authorization = matlab.net.http.HeaderField( ...
                "Authorization", "Bearer " + obj.Authenticator.getAccessToken());
            request = request.addFields(authorization);

            response = obj.HttpClient.send(request, uri, options);
            onedrive.internal.throwIfRequestFailed(response, action)
        end

        function uri = getItemUri(obj, remotePath, relationship)
        % getItemUri - URI of a relationship or action of the item at a path
        %
        %   getItemUri(client, "/Data/a b.tif", "content") returns
        %   <DriveUrl>/root:/Data/a%20b.tif:/content, the path-based
        %   address of Microsoft Graph. For the root folder it returns
        %   <DriveUrl>/root/<relationship>. matlab.net.URI percent-encodes
        %   the path segments.

            pathSegments = splitRemotePath(remotePath);
            uri = matlab.net.URI(obj.DriveUrl);

            if isempty(pathSegments)
                uri.Path = [uri.Path, "root", relationship];
            else
                pathSegments(end) = pathSegments(end) + ":";
                uri.Path = [uri.Path, "root:", pathSegments, relationship];
            end
        end
    end
end

function pathSegments = splitRemotePath(remotePath)
% splitRemotePath - Split a OneDrive path into its folder and file names
%
%   Returns a string row vector, which is empty for the root folder.
    pathSegments = split(remotePath, "/")';
    pathSegments(pathSegments == "") = [];
end

function items = toCellColumn(value)
% toCellColumn - Return a decoded JSON array of objects as a cell column of structs
%
%   jsondecode returns a struct array if all objects have the same
%   properties, a cell array if they differ, and [] for an empty array.
    if iscell(value)
        items = value(:);
    elseif isstruct(value)
        items = num2cell(value(:));
    else
        items = cell(0, 1);
    end
end

function body = createBody(bytes)
% createBody - Create a message body that is sent as the given bytes
%
%   Setting Payload skips the conversion that matlab.net.http applies to
%   MessageBody.Data according to the content type.
    body = matlab.net.http.MessageBody();
    body.Payload = bytes;
end

function deleteIfFile(filePath)
    if isfile(filePath)
        delete(filePath)
    end
end

function mustBeFragmentSize(fragmentSize)
% mustBeFragmentSize - Validate the size of an upload fragment
    requiredFactor = 327680; % 320 KiB
    upperLimit = 60 * 1024^2; % 60 MiB

    isValid = fragmentSize > 0 && fragmentSize < upperLimit ...
        && mod(fragmentSize, requiredFactor) == 0;
    if ~isValid
        error("onedrive:Client:InvalidFragmentSize", ...
            "FragmentSize must be a positive multiple of %d bytes (320 KiB) below %d bytes (60 MiB).", ...
            requiredFactor, upperLimit)
    end
end

function clientId = getSavedClientId()
    preferenceGroup = onedrive.internal.preferenceGroup();
    if ~ispref(preferenceGroup, "ClientId")
        error("onedrive:Client:NoAppRegistration", ...
            "No app registration is saved. Pass ClientId, or save one with " ...
            + "onedrive.setAppRegistration.")
    end
    clientId = string(getpref(preferenceGroup, "ClientId"));
end

function tenantId = getSavedTenantId()
    preferenceGroup = onedrive.internal.preferenceGroup();
    if ispref(preferenceGroup, "TenantId")
        tenantId = string(getpref(preferenceGroup, "TenantId"));
    else
        tenantId = "organizations";
    end
end

function tokenStorage = getDefaultTokenStorage()
    if isVaultWritable()
        tokenStorage = "vault";
    else
        tokenStorage = "memory";
    end
end

function isWritable = isVaultWritable()
% isVaultWritable - True if the MATLAB vault can be written from code
%
%   importSecrets, which onedrive.internal.VaultTokenStore writes with,
%   exists from R2026a.
    isWritable = ~isMATLABReleaseOlderThan("R2026a");
end
