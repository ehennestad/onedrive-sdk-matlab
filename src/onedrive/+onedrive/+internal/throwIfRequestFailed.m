function throwIfRequestFailed(response, action)
% throwIfRequestFailed - Throw an error for a response with an error status
%
%   onedrive.internal.throwIfRequestFailed(response, action) does nothing
%   if the status code of the matlab.net.http.ResponseMessage is below
%   400. Otherwise it throws an error whose message starts with action,
%   for example "Listing the folder /Data".
%
%   Microsoft Graph describes an error as {"error": {"code", "message"}}.
%   For such a response the error identifier is "onedrive:Graph:<code>",
%   for example onedrive:Graph:itemNotFound or
%   onedrive:Graph:nameAlreadyExists. For any other response it is
%   onedrive:Graph:RequestFailed.

    arguments
        response (1,1) matlab.net.http.ResponseMessage
        action (1,1) string
    end

    firstErrorStatus = 400;
    statusCode = double(response.StatusCode);

    if statusCode >= firstErrorStatus
        body = response.Body.Data;
        if isstruct(body) && isfield(body, "error")
            errorId = "onedrive:Graph:" + matlab.lang.makeValidName(body.error.code);
            error(errorId, "%s failed with HTTP status %d (%s): %s", ...
                action, statusCode, body.error.code, body.error.message)
        else
            error("onedrive:Graph:RequestFailed", "%s failed with HTTP status %d (%s).", ...
                action, statusCode, getReasonPhrase(response.StatusCode))
        end
    end
end
