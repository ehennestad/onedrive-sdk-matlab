function rootDir = toolboxdir()
    % TOOLBOXDIR Return the root directory of the toolbox
    %
    %   ROOTDIR = TOOLBOXDIR() returns the folder that contains the
    %   +onedrive namespace folder: the installation folder of the toolbox,
    %   or src/onedrive in a clone of the repository.
    %
    %   Example:
    %       rootDir = onedrive.toolboxdir()
    %
    %   See also onedrive.toolboxversion

    namespaceDir = fileparts(mfilename('fullpath'));
    rootDir = fileparts(namespaceDir);
end
