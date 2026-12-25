classdef MemoryTokenStore < onedrive.internal.TokenStore
% MemoryTokenStore - Keep a refresh token in memory only
%
%   store = onedrive.internal.MemoryTokenStore() creates an empty store.
%
%   store = onedrive.internal.MemoryTokenStore(token) creates a store that
%   holds token.
%
%   The token is lost when the store is deleted, so a new MATLAB session
%   needs a new login.

    properties (Access = private)
        Token (1,1) string = ""
    end

    methods
        function obj = MemoryTokenStore(token)
            arguments
                token (1,1) string = ""
            end
            obj.Token = token;
        end

        function token = readToken(obj)
            token = obj.Token;
        end

        function writeToken(obj, token)
            arguments
                obj
                token (1,1) string
            end
            obj.Token = token;
        end

        function removeToken(obj)
            obj.Token = "";
        end
    end
end
