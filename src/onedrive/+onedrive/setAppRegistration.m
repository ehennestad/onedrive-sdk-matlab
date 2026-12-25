function setAppRegistration(clientId, options)
% setAppRegistration - Save the app registration that onedrive.Client uses by default
%
%   onedrive.setAppRegistration(clientId) saves the Application (client)
%   ID of a Microsoft Entra app registration in the MATLAB preferences.
%   onedrive.Client() then uses it without a ClientId argument, in this
%   and later MATLAB sessions.
%
%   onedrive.setAppRegistration(clientId, TenantId=tenantId) also saves
%   the tenant to sign in to. tenantId is the Directory (tenant) ID of the
%   app registration, a domain name of the tenant, or one of
%   "organizations", "common" and "consumers". The default is
%   "organizations", which accepts the work or school account of any
%   organisation.
%
%   The client ID of a public client is not a secret.
%
%   Example:
%       onedrive.setAppRegistration("11111111-2222-3333-4444-555555555555", ...
%           TenantId="66666666-7777-8888-9999-000000000000")
%       client = onedrive.Client();
%
%   See also onedrive.Client

    arguments
        clientId (1,1) string {mustBeNonzeroLengthText}
        options.TenantId (1,1) string {mustBeNonzeroLengthText} = "organizations"
    end

    preferenceGroup = onedrive.internal.preferenceGroup();
    setpref(preferenceGroup, "ClientId", char(clientId));
    setpref(preferenceGroup, "TenantId", char(options.TenantId));
end
