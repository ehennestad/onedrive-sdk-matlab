classdef TokenStoreTest < matlab.unittest.TestCase
% TokenStoreTest - Tests for the token stores in onedrive.internal
%
%   The vault test writes a secret with a name of its own to the MATLAB
%   vault of the user who runs the tests, and removes it.

    properties (Constant)
        % A token with characters that have a meaning in an env file
        Token = "1.AXoA-token_with.special#characters$HOME='quoted' ""double"" =/+ æøå"
    end

    methods (Test)
        function memoryStoreKeepsToken(testCase)
            store = onedrive.internal.MemoryTokenStore();
            testCase.verifyEqual(store.readToken(), "")

            store.writeToken(testCase.Token)
            testCase.verifyEqual(store.readToken(), testCase.Token)

            store.removeToken()
            testCase.verifyEqual(store.readToken(), "")
        end

        function vaultStoreKeepsToken(testCase)
            testCase.assumeFalse(isMATLABReleaseOlderThan("R2026a"), ...
                "Writing to the vault from code needs importSecrets (R2026a).")

            secretName = "OneDriveSdkTest_" + onedrive.internal.createRandomHexString();
            store = onedrive.internal.VaultTokenStore(secretName);
            testCase.addTeardown(@() store.removeToken())

            testCase.verifyEqual(store.readToken(), "")

            store.writeToken(testCase.Token)
            testCase.verifyEqual(store.readToken(), testCase.Token)

            % A second store with the same name stands for a later MATLAB session
            testCase.verifyEqual( ...
                onedrive.internal.VaultTokenStore(secretName).readToken(), testCase.Token)

            store.writeToken("replacement-token")
            testCase.verifyEqual(store.readToken(), "replacement-token")

            store.removeToken()
            testCase.verifyEqual(store.readToken(), "")
            testCase.verifyFalse(isSecret(secretName))
        end
    end
end
