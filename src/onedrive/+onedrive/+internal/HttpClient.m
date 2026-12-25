classdef HttpClient < handle
% HttpClient - Send HTTP requests with matlab.net.http
%
%   onedrive.Client and onedrive.internal.Authenticator send every request
%   through an object of this class. A subclass that overrides send and
%   download can return prepared responses, which is how the tests run
%   without a network connection.

    methods
        function response = send(~, request, uri, options)
        % send - Send a request and return the response
        %
        %   response = send(httpClient, request, uri) sends the
        %   matlab.net.http.RequestMessage to uri and returns the
        %   matlab.net.http.ResponseMessage. A response with an error
        %   status is returned, not thrown.
        %
        %   response = send(httpClient, request, uri, options) uses the
        %   given matlab.net.http.HTTPOptions.

            arguments
                ~
                request (1,1) matlab.net.http.RequestMessage
                uri (1,1) matlab.net.URI
                options (1,1) matlab.net.http.HTTPOptions = matlab.net.http.HTTPOptions()
            end

            response = request.send(uri, options);
        end

        function response = download(~, request, uri, filePath)
        % download - Send a request and write the response body to a file
        %
        %   response = download(httpClient, request, uri, filePath) streams
        %   the body of a successful response to filePath, replacing an
        %   existing file. No file is written for a response with an error
        %   status.

            arguments
                ~
                request (1,1) matlab.net.http.RequestMessage
                uri (1,1) matlab.net.URI
                filePath (1,1) string
            end

            consumer = matlab.net.http.io.FileConsumer(filePath);
            response = request.send(uri, matlab.net.http.HTTPOptions(), consumer);
        end
    end
end
