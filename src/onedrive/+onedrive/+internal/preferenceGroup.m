function groupName = preferenceGroup()
% preferenceGroup - Name of the MATLAB preference group of the toolbox
%
%   groupName = onedrive.internal.preferenceGroup() returns the group that
%   onedrive.setAppRegistration writes with setpref and onedrive.Client
%   reads with getpref.

    groupName = "OneDriveSdkMatlab";
end
