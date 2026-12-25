function form = parseFormBody(request)
% parseFormBody - Decode the form in the body of a request
%
%   form = parseFormBody(request) returns a struct with one string field
%   per parameter of the application/x-www-form-urlencoded body of the
%   matlab.net.http.RequestMessage.

    form = parseQueryString(string(request.Body.Data));
end
