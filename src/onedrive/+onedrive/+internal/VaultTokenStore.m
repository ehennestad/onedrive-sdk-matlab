classdef VaultTokenStore < onedrive.internal.TokenStore
% VaultTokenStore - Keep a refresh token in the MATLAB vault
%
%   store = onedrive.internal.VaultTokenStore(secretName) stores the token
%   as the vault secret secretName. The vault is encrypted and persists
%   between MATLAB sessions.
%
%   Requires MATLAB R2026a or later, the first release with importSecrets.
%
%   See also getSecret, importSecrets, removeSecret

    properties (SetAccess = immutable)
        SecretName (1,1) string
    end

    methods
        function obj = VaultTokenStore(secretName)
            arguments
                secretName (1,1) string
            end
            obj.SecretName = secretName;
        end

        function token = readToken(obj)
            if isSecret(obj.SecretName)
                encodedToken = getSecret(obj.SecretName);
                token = string(native2unicode(matlab.net.base64decode(encodedToken), "UTF-8"));
            else
                token = "";
            end
        end

        function writeToken(obj, token)
            arguments
                obj
                token (1,1) string
            end

            % importSecrets is the only vault function that takes the value
            % from code (setSecret prompts for it), and it reads the value
            % from an env file. The parser of that file gives "#", "$" and
            % quotes a meaning, and the characters of a refresh token are
            % not specified, so the token is stored base64-encoded.
            encodedToken = matlab.net.base64encode(unicode2native(token, "UTF-8"));

            envFilePath = string(tempname) + ".env";
            createPrivateFile(envFilePath)
            cleanup = onCleanup(@() delete(envFilePath));

            fileId = fopen(envFilePath, "w");
            fprintf(fileId, "%s=%s\n", obj.SecretName, encodedToken);
            fclose(fileId);

            importSecrets(envFilePath, Overwrite=true, FileType="env", ExpandVariables=false);
        end

        function removeToken(obj)
            if isSecret(obj.SecretName)
                removeSecret(obj.SecretName);
            end
        end
    end
end

function createPrivateFile(filePath)
% createPrivateFile - Create an empty file that only its owner can read and write
%
%   The folder returned by tempname can be readable by other users of the
%   computer, and fileattrib cannot remove read permission.

    file = java.io.File(filePath);
    file.createNewFile();

    isOwnerOnly = true;
    file.setReadable(false, ~isOwnerOnly);
    file.setReadable(true, isOwnerOnly);
    file.setWritable(false, ~isOwnerOnly);
    file.setWritable(true, isOwnerOnly);
end
