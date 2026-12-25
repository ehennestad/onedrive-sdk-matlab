classdef (Abstract) TokenStore < handle
% TokenStore - Interface for keeping a refresh token between logins
%
%   See also onedrive.internal.VaultTokenStore,
%   onedrive.internal.MemoryTokenStore

    methods (Abstract)
        % readToken - Return the stored refresh token, or "" if there is none
        token = readToken(obj)

        % writeToken - Store a refresh token, replacing the stored one
        writeToken(obj, token)

        % removeToken - Remove the stored refresh token, if there is one
        removeToken(obj)
    end
end
