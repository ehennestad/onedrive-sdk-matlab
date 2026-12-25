function codeVerifier = createCodeVerifier()
% createCodeVerifier - Create a random code verifier for PKCE
%
%   codeVerifier = onedrive.internal.createCodeVerifier() returns a string
%   of 64 hexadecimal characters. RFC 7636 requires 43 to 128 characters
%   from the set A-Z, a-z, 0-9, "-", ".", "_" and "~".
%
%   See also onedrive.internal.computeCodeChallenge

    codeVerifier = onedrive.internal.createRandomHexString() ...
        + onedrive.internal.createRandomHexString();
end
