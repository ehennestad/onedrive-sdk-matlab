function encodedText = percentEncode(text)
% percentEncode - Percent-encode text for use as a URL query value
%
%   encodedText = onedrive.internal.percentEncode(text) keeps the
%   unreserved characters of RFC 3986 (A-Z, a-z, 0-9, "-", ".", "_", "~")
%   and replaces every other byte of the UTF-8 encoding of text with "%"
%   and two hexadecimal digits. A space becomes "%20".

    arguments
        text (1,1) string
    end

    unreservedCharacters = ['A':'Z', 'a':'z', '0':'9', '-._~'];

    bytes = unicode2native(char(text), "UTF-8");
    encodedParts = compose("%%%02X", bytes(:));

    isUnreserved = ismember(char(bytes(:)), unreservedCharacters);
    encodedParts(isUnreserved) = string(num2cell(char(bytes(isUnreserved))))';

    encodedText = join(encodedParts, "");
end
