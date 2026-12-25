function codeChallenge = computeCodeChallenge(codeVerifier)
% computeCodeChallenge - Compute the S256 code challenge of a PKCE code verifier
%
%   codeChallenge = onedrive.internal.computeCodeChallenge(codeVerifier)
%   returns the SHA-256 hash of codeVerifier, base64url-encoded without
%   padding, as RFC 7636 defines the S256 method.
%
%   See also onedrive.internal.createCodeVerifier

    arguments
        codeVerifier (1,1) string
    end

    messageDigest = java.security.MessageDigest.getInstance("SHA-256");
    hash = typecast(messageDigest.digest(uint8(char(codeVerifier))), "uint8");

    % base64url replaces the two characters of base64 that have a meaning
    % in a URL and drops the padding
    codeChallenge = string(matlab.net.base64encode(hash));
    codeChallenge = replace(codeChallenge, ["+", "/"], ["-", "_"]);
    codeChallenge = erase(codeChallenge, "=");
end
