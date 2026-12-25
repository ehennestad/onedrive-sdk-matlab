classdef AppRegistrationTest < matlab.unittest.TestCase
% AppRegistrationTest - Tests for the saved app registration
%
%   The tests change the MATLAB preference group of the toolbox. The
%   preferences that the group held before the tests are restored
%   afterwards.

    methods (TestMethodSetup)
        function removeSavedAppRegistration(testCase)
            preferenceGroup = onedrive.internal.preferenceGroup();

            if ispref(preferenceGroup)
                savedPreferences = getpref(preferenceGroup);
            else
                savedPreferences = struct();
            end
            testCase.addTeardown(@() restorePreferences(preferenceGroup, savedPreferences))

            removePreferenceGroup(preferenceGroup)
        end
    end

    methods (Test)
        function clientWithoutAppRegistrationIsAnError(testCase)
            testCase.verifyError(@() onedrive.Client(TokenStorage="memory"), ...
                "onedrive:Client:NoAppRegistration")
        end

        function clientUsesSavedAppRegistration(testCase)
            onedrive.setAppRegistration("saved-client-id", TenantId="saved-tenant-id")

            client = onedrive.Client(TokenStorage="memory");

            testCase.verifyEqual(client.ClientId, "saved-client-id")
            testCase.verifyEqual(client.TenantId, "saved-tenant-id")
        end

        function savedTenantDefaultsToOrganizations(testCase)
            onedrive.setAppRegistration("saved-client-id")

            client = onedrive.Client(TokenStorage="memory");

            testCase.verifyEqual(client.TenantId, "organizations")
        end

        function argumentsOverrideSavedAppRegistration(testCase)
            onedrive.setAppRegistration("saved-client-id", TenantId="saved-tenant-id")

            client = onedrive.Client(ClientId="other-client-id", ...
                TenantId="other-tenant-id", TokenStorage="memory");

            testCase.verifyEqual(client.ClientId, "other-client-id")
            testCase.verifyEqual(client.TenantId, "other-tenant-id")
        end
    end
end

function removePreferenceGroup(preferenceGroup)
    if ispref(preferenceGroup)
        rmpref(preferenceGroup)
    end
end

function restorePreferences(preferenceGroup, savedPreferences)
    removePreferenceGroup(preferenceGroup)
    preferenceNames = string(fieldnames(savedPreferences))';
    for preferenceName = preferenceNames
        setpref(preferenceGroup, preferenceName, savedPreferences.(preferenceName))
    end
end
