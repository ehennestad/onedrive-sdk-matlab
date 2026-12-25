classdef FakeHttpClient < onedrive.internal.HttpClient
% FakeHttpClient - HTTP client that records requests and returns queued responses
%
%   Queue one response per request that the code under test sends, in the
%   order of the requests. A request without a queued response is an
%   error.

    properties (SetAccess = private)
        % Requests - The requests sent so far
        Requests (1,:) matlab.net.http.RequestMessage

        % Uris - Destination of each request
        Uris (1,:) matlab.net.URI

        % Options - HTTPOptions of each request
        Options (1,:) matlab.net.http.HTTPOptions
    end

    properties (Access = private)
        QueuedResponses (1,:) matlab.net.http.ResponseMessage
        QueuedFileContents (1,:) cell
    end

    methods
        function queueJsonResponse(obj, statusCode, jsonText)
        % queueJsonResponse - Queue a response with a JSON body
        %
        %   The body data is the decoded JSON, as matlab.net.http delivers
        %   a response with content type application/json.
            response = matlab.net.http.ResponseMessage( ...
                createStatusLine(statusCode), ...
                matlab.net.http.field.ContentTypeField("application/json"), ...
                matlab.net.http.MessageBody(jsondecode(jsonText)));
            obj.queue(response, [])
        end

        function queueResponse(obj, statusCode, header)
        % queueResponse - Queue a response without a body
        %
        %   As in a response that matlab.net.http receives without a body,
        %   Body is a MessageBody with empty Data.
            arguments
                obj
                statusCode (1,1) double
                header (1,:) matlab.net.http.HeaderField = matlab.net.http.HeaderField.empty
            end
            response = matlab.net.http.ResponseMessage( ...
                createStatusLine(statusCode), header, matlab.net.http.MessageBody());
            obj.queue(response, [])
        end

        function queueFileResponse(obj, fileContent)
        % queueFileResponse - Queue a successful response to a download request
            arguments
                obj
                fileContent (1,:) uint8
            end
            response = matlab.net.http.ResponseMessage( ...
                createStatusLine(200), [], matlab.net.http.MessageBody());
            obj.queue(response, fileContent)
        end

        function forgetRequests(obj)
        % forgetRequests - Clear the record of sent requests
            obj.Requests = matlab.net.http.RequestMessage.empty;
            obj.Uris = matlab.net.URI.empty;
            obj.Options = matlab.net.http.HTTPOptions.empty;
        end

        function response = send(obj, request, uri, options)
            arguments
                obj
                request (1,1) matlab.net.http.RequestMessage
                uri (1,1) matlab.net.URI
                options (1,1) matlab.net.http.HTTPOptions = matlab.net.http.HTTPOptions()
            end
            obj.record(request, uri, options)
            response = obj.takeNextResponse();
        end

        function response = download(obj, request, uri, filePath)
            arguments
                obj
                request (1,1) matlab.net.http.RequestMessage
                uri (1,1) matlab.net.URI
                filePath (1,1) string
            end
            obj.record(request, uri, matlab.net.http.HTTPOptions())
            [response, fileContent] = obj.takeNextResponse();

            % Like matlab.net.http.io.FileConsumer, write a file for a
            % successful response only
            if response.StatusCode == matlab.net.http.StatusCode.OK
                fileId = fopen(filePath, "w");
                fwrite(fileId, fileContent, "uint8");
                fclose(fileId);
            end
        end
    end

    methods (Access = private)
        function queue(obj, response, fileContent)
            obj.QueuedResponses(end+1) = response;
            obj.QueuedFileContents{end+1} = fileContent;
        end

        function record(obj, request, uri, options)
            obj.Requests(end+1) = request;
            obj.Uris(end+1) = uri;
            obj.Options(end+1) = options;
        end

        function [response, fileContent] = takeNextResponse(obj)
            if isempty(obj.QueuedResponses)
                error("FakeHttpClient:NoQueuedResponse", ...
                    "Request number %d was sent, but no response is queued for it.", ...
                    numel(obj.Requests))
            end
            response = obj.QueuedResponses(1);
            fileContent = obj.QueuedFileContents{1};
            obj.QueuedResponses(1) = [];
            obj.QueuedFileContents(1) = [];
        end
    end
end

function statusLine = createStatusLine(statusCode)
    statusLine = matlab.net.http.StatusLine("HTTP/1.1", matlab.net.http.StatusCode(statusCode));
end
