function redirect = parseRedirectRequest(requestLine)
% parseRedirectRequest - Read the authorization result from an HTTP request line
%
%   redirect = onedrive.internal.parseRedirectRequest(requestLine) reads
%   the query of the request line that a browser sends when the Microsoft
%   identity platform redirects it to the redirect URI, for example
%   "GET /?code=abc&state=xyz HTTP/1.1".
%
%   redirect is a struct with the string fields Code, State, Error and
%   ErrorDescription. A field is "" if the query does not have the
%   parameter. A successful authorization has code and state, a failed one
%   has error and error_description.

    arguments
        requestLine (1,1) string
    end

    redirect = struct( ...
        "Code", "", ...
        "State", "", ...
        "Error", "", ...
        "ErrorDescription", "");

    fieldNameOfParameter = struct( ...
        "code", "Code", ...
        "state", "State", ...
        "error", "Error", ...
        "error_description", "ErrorDescription");

    queryString = regexp(requestLine, "^GET \S*?\?(\S*) HTTP/", "tokens", "once");
    if isempty(queryString)
        queryParts = strings(1, 0);
    else
        queryParts = split(queryString, "&")';
    end

    for queryPart = queryParts
        [parameterName, parameterValue] = strtok(queryPart, "=");
        if isfield(fieldNameOfParameter, parameterName)
            % urldecode also turns "+" into a space, as a query value requires
            parameterValue = urldecode(extractAfter(parameterValue, 1));
            redirect.(fieldNameOfParameter.(parameterName)) = string(parameterValue);
        end
    end
end
