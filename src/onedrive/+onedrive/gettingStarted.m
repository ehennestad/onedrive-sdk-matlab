function gettingStarted()
    % GETTINGSTARTED Open the getting started guide for the toolbox
    %
    %   GETTINGSTARTED() opens the getting started guide for the toolbox.
    %
    %   Example:
    %       onedrive.gettingStarted()
    %
    %   See also onedrive.toolboxdir, onedrive.toolboxversion

    % Display welcome message
    fprintf('Welcome to %s!\n\n', 'OneDrive SDK for MATLAB');
    fprintf('%s\n\n', 'Unofficial OneDrive SDK for MATLAB, built on Microsoft Graph');
    
    % Display version information
    fprintf('Version: %s\n', onedrive.toolboxversion());
    
    % Display directory information
    fprintf('Toolbox directory: %s\n\n', onedrive.toolboxdir());
    
    % Display available functions
    fprintf('Available functions:\n');
    fprintf('  - onedrive.setAppRegistration\n');
    fprintf('  - onedrive.Client (login, logout, listFolder, downloadFile, uploadFile)\n');
    fprintf('  - onedrive.toolboxdir\n');
    fprintf('  - onedrive.toolboxversion\n');
    fprintf('  - onedrive.gettingStarted\n\n');
    
    % Display examples
    fprintf('Examples:\n');
    examplesDir = fullfile(onedrive.toolboxdir(), 'examples');
    if isfolder(examplesDir)
        exampleFiles = dir(fullfile(examplesDir, '*.m'));
        if ~isempty(exampleFiles)
            for i = 1:length(exampleFiles)
                fprintf('  - %s\n', exampleFiles(i).name);
            end
        else
            fprintf('  No examples found.\n');
        end
    else
        fprintf('  Examples directory not found.\n');
    end
    
    fprintf('\nFor more information, see https://github.com/ehennestad/onedrive-sdk-matlab\n');
end
