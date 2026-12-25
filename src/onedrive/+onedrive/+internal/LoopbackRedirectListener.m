classdef LoopbackRedirectListener < handle
% LoopbackRedirectListener - Receive the redirect of an authorization on localhost
%
%   listener = onedrive.internal.LoopbackRedirectListener() starts
%   listening on a free TCP port of the loopback address 127.0.0.1. The
%   Port property holds the port, which the redirect URI
%   "http://localhost:<Port>" must name.
%
%   redirect = waitForRedirect(listener, timeout) waits until a browser
%   requests the redirect URI with the result of the authorization.
%
%   The listener stops listening when it is deleted.
%
%   See also onedrive.internal.parseRedirectRequest

    properties (SetAccess = private)
        % Port - TCP port the listener accepts connections on
        Port (1,1) double
    end

    properties (Access = private)
        ServerSocket % java.net.ServerSocket
    end

    properties (Constant, Access = private)
        % Time one wait for a connection lasts. MATLAB handles Ctrl+C
        % between waits.
        AcceptTimeoutInMilliseconds = 500

        % Time to wait for the request line of an accepted connection. A
        % browser can open a connection without sending a request.
        ReadTimeoutInMilliseconds = 2000
    end

    methods
        function obj = LoopbackRedirectListener()
            loopbackAddress = java.net.InetAddress.getByName("127.0.0.1");
            anyFreePort = 0;
            maxPendingConnections = 10;

            obj.ServerSocket = java.net.ServerSocket( ...
                anyFreePort, maxPendingConnections, loopbackAddress);
            obj.ServerSocket.setSoTimeout(obj.AcceptTimeoutInMilliseconds);
            obj.Port = obj.ServerSocket.getLocalPort();
        end

        function delete(obj)
            if ~isempty(obj.ServerSocket)
                obj.ServerSocket.close();
            end
        end

        function redirect = waitForRedirect(obj, timeout)
        % waitForRedirect - Wait for the request that carries the authorization result
        %
        %   redirect = waitForRedirect(listener, timeout) answers incoming
        %   HTTP requests until one has a "code" or an "error" query
        %   parameter, and returns the struct that
        %   onedrive.internal.parseRedirectRequest creates from it. Other
        %   requests, such as the one for /favicon.ico, are answered with
        %   status 404.
        %
        %   timeout is a duration. An error with identifier
        %   onedrive:Login:Timeout is thrown when it has passed.

            arguments
                obj
                timeout (1,1) duration
            end

            deadline = datetime("now") + timeout;
            hasResult = false;

            while ~hasResult && datetime("now") < deadline
                connection = obj.acceptConnection();
                if ~isempty(connection)
                    redirect = answerRequest(connection, obj.ReadTimeoutInMilliseconds);
                    hasResult = (redirect.Code ~= "") || (redirect.Error ~= "");
                end
            end

            if ~hasResult
                error("onedrive:Login:Timeout", ...
                    "No sign-in was completed in the browser within %s. Call login again.", ...
                    string(timeout))
            end
        end
    end

    methods (Access = private)
        function connection = acceptConnection(obj)
        % acceptConnection - Return the next connection, or [] if none arrives in time
            try
                connection = obj.ServerSocket.accept();
            catch exception
                rethrowUnlessSocketTimeout(exception)
                connection = [];
            end
        end
    end
end

function redirect = answerRequest(connection, readTimeoutInMilliseconds)
% answerRequest - Read one HTTP request, answer it and close the connection
    cleanup = onCleanup(@() connection.close());
    connection.setSoTimeout(readTimeoutInMilliseconds);

    reader = java.io.BufferedReader( ...
        java.io.InputStreamReader(connection.getInputStream(), "UTF-8"));
    try
        % readLine returns [] when the browser closes the connection
        % without sending a request
        requestLine = string(reader.readLine());
    catch exception
        rethrowUnlessSocketTimeout(exception)
        requestLine = "";
    end
    if isempty(requestLine)
        requestLine = "";
    end

    redirect = onedrive.internal.parseRedirectRequest(requestLine);

    if redirect.Code ~= ""
        statusLine = "HTTP/1.1 200 OK";
        message = "Sign-in completed. You can close this window and return to MATLAB.";
    elseif redirect.Error ~= ""
        statusLine = "HTTP/1.1 200 OK";
        message = "Sign-in failed. Return to MATLAB for the error message.";
    else
        statusLine = "HTTP/1.1 404 Not Found";
        message = "Not found.";
    end

    writeResponse(connection, statusLine, message)
end

function writeResponse(connection, statusLine, message)
% writeResponse - Send an HTTP response with a one-line HTML page
    pageTemplate = [ ...
        '<!DOCTYPE html><html><head><meta charset="utf-8">', ...
        '<title>OneDrive SDK for MATLAB</title></head><body><p>%s</p></body></html>'];
    page = unicode2native(sprintf(pageTemplate, message), "UTF-8");
    header = unicode2native(sprintf( ...
        '%s\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n', ...
        statusLine, numel(page)), "UTF-8");

    % Java bytes are signed
    outputStream = connection.getOutputStream();
    outputStream.write(typecast([header, page], "int8"));
    outputStream.flush();
end

function rethrowUnlessSocketTimeout(exception)
% rethrowUnlessSocketTimeout - Rethrow every exception that is not a Java socket timeout
    isSocketTimeout = isa(exception, "matlab.exception.JavaException") ...
        && isa(exception.ExceptionObject, "java.net.SocketTimeoutException");
    if ~isSocketTimeout
        rethrow(exception)
    end
end
