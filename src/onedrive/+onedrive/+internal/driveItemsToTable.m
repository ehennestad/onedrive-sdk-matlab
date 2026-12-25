function items = driveItemsToTable(driveItems)
% driveItemsToTable - Convert driveItem resources of Microsoft Graph to a table
%
%   items = onedrive.internal.driveItemsToTable(driveItems) takes a cell
%   array of structs, each a decoded driveItem with the properties id,
%   name, size, lastModifiedDateTime and webUrl, and with the folder facet
%   if the item is a folder.
%
%   items is a table with one row per item and the variables:
%       Name         - string, file or folder name
%       IsFolder     - logical
%       Size         - double, size in bytes
%       LastModified - datetime in UTC
%       Id           - string, identifier of the item in the drive
%       WebUrl       - string, URL that shows the item in the browser

    arguments
        driveItems (:,1) cell
    end

    numItems = numel(driveItems);
    name = strings(numItems, 1);
    isFolder = false(numItems, 1);
    sizeInBytes = zeros(numItems, 1);
    lastModified = NaT(numItems, 1, "TimeZone", "UTC");
    id = strings(numItems, 1);
    webUrl = strings(numItems, 1);

    for i = 1:numItems
        driveItem = driveItems{i};
        name(i) = driveItem.name;
        isFolder(i) = isfield(driveItem, "folder");
        sizeInBytes(i) = driveItem.size;
        lastModified(i) = parseTimestamp(driveItem.lastModifiedDateTime);
        id(i) = driveItem.id;
        webUrl(i) = driveItem.webUrl;
    end

    items = table(name, isFolder, sizeInBytes, lastModified, id, webUrl, ...
        VariableNames=["Name", "IsFolder", "Size", "LastModified", "Id", "WebUrl"]);
end

function timestamp = parseTimestamp(text)
% parseTimestamp - Parse an ISO 8601 timestamp in UTC, such as 2026-12-01T12:34:56Z
    % ISO 8601 allows a fraction of a second, which the input format does not accept
    textInWholeSeconds = regexprep(text, "\.\d+", "");
    timestamp = datetime(textInWholeSeconds, ...
        InputFormat="yyyy-MM-dd'T'HH:mm:ssX", TimeZone="UTC");
end
