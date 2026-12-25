function parameters = parseQueryString(queryString)
% parseQueryString - Decode "name=value&name=value" into a struct of strings

    arguments
        queryString (1,1) string
    end

    parameters = struct();
    for part = split(queryString, "&")'
        [name, value] = strtok(part, "=");
        parameters.(urldecode(name)) = string(urldecode(extractAfter(value, 1)));
    end
end
