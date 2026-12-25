# OneDrive SDK for MATLAB

[![Version Number](https://img.shields.io/github/v/release/ehennestad/onedrive-sdk-matlab?label=version)](https://github.com/ehennestad/onedrive-sdk-matlab/releases/latest)
[![Run tests](https://github.com/ehennestad/onedrive-sdk-matlab/actions/workflows/run-tests.yml/badge.svg)](https://github.com/ehennestad/onedrive-sdk-matlab/actions/workflows/run-tests.yml)
[![MATLAB Code Issues](.github/badges/code_issues.svg)](https://github.com/ehennestad/onedrive-sdk-matlab/security/code-scanning)
[![Run Codespell](https://github.com/ehennestad/onedrive-sdk-matlab/actions/workflows/run-codespell.yml/badge.svg)](https://github.com/ehennestad/onedrive-sdk-matlab/actions/workflows/run-codespell.yml)
[![Maintenance](https://img.shields.io/badge/Maintained%3F-yes-green.svg)](https://gitHub.com/ehennestad/onedrive-sdk-matlab/graphs/commit-activity)

Unofficial OneDrive SDK for MATLAB, built on Microsoft Graph

## Description

Log in to OneDrive from MATLAB and list, upload and download files through the Microsoft Graph API.

`onedrive.Client` works on the OneDrive of the signed-in user (`/me/drive` in Microsoft Graph v1.0):

| Method | What it does |
|---|---|
| `login` | Signs in with the authorization code flow and PKCE in the system browser, or with the device code flow. |
| `logout` | Removes the access token and the stored refresh token. |
| `listFolder` | Returns a table with `Name`, `IsFolder`, `Size`, `LastModified`, `Id` and `WebUrl` for the items in one folder. |
| `downloadFile` | Streams a file to a local folder. An existing local file is kept unless `Overwrite=true`. |
| `uploadFile` | Uploads a local file. A file larger than `FragmentSize` (default 10 MiB) is sent in fragments through an upload session. An existing remote file is kept unless `ConflictBehavior` is `"replace"` or `"rename"`. |

> [!NOTE]
> The requests are written from Microsoft's documentation and are tested against prepared responses with the documented shapes. Login, listing, download and upload have not yet been run against a OneDrive account.

## Requirements and installation
It is recommended to use **MATLAB R2021a** or later.
The following MathWorks products are required:
- MATLAB

MATLAB must run with its Java Virtual Machine, which is the default. Keeping a login between MATLAB sessions requires R2026a or later, the first release that can write to the MATLAB vault from code (`importSecrets`). In earlier releases the login lasts as long as the `onedrive.Client` object.

Users or developers who clone the repository using git can use [MatBox](https://github.com/ehennestad/MatBox) to quickly install this project's [requirements](./requirements.txt) (if any):

```matlab
onedrivetools.installMatBox() % If MatBox is not installed
matbox.installRequirements(path/to/toolboxRootDir)
```

## Register an app in Microsoft Entra

Microsoft Graph issues tokens only to a registered application, so the toolbox needs the client ID of an app registration in your organisation's Microsoft Entra tenant. The labels below are those of Microsoft's [quickstart](https://learn.microsoft.com/en-us/entra/identity-platform/quickstart-register-app) and [desktop app configuration](https://learn.microsoft.com/en-us/entra/identity-platform/scenario-desktop-app-configuration) pages. The quickstart states that registering an app requires at least the Application Developer role.

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Browse to **Entra ID** > **App registrations** and select **New registration**.
3. Enter a **Name**, for example `MATLAB OneDrive`.
4. Under **Supported account types**, select **Single tenant only** to sign in with accounts of your own organisation.
5. Select **Register**. On the **Overview** page, copy the **Application (client) ID** and the **Directory (tenant) ID**.
6. For the browser login: under **Manage**, select **Authentication** and add the platform **Mobile and desktop applications** with the redirect URI `http://localhost`. Use that exact value, without a port. The toolbox listens on a free port, and the identity platform ignores the port when it compares a localhost redirect URI.
7. For the device code login: under **Manage** > **Authentication** > **Advanced settings**, set **Allow public client flows** to **Yes** and select **Save**.

The app registration has no client secret. The toolbox signs in as a public client and requests the delegated Microsoft Graph permissions `Files.ReadWrite` and `offline_access`.

## Getting started

Save the app registration once. It is stored in the MATLAB preferences. The client ID is not a secret.

```matlab
onedrive.setAppRegistration("<Application (client) ID>", TenantId="<Directory (tenant) ID>")
```

Log in. The Microsoft sign-in page opens in the system browser, and `login` returns when the sign-in is completed.

```matlab
client = onedrive.Client();
client.login()
```

On a computer without a browser, use the device code flow. `login` prints a URL and a code to enter there, on any device.

```matlab
client.login(Method="devicecode")
```

List, download and upload. Paths are relative to the root of the drive and use `/` as separator.

```matlab
items = client.listFolder("/Documents");
recordings = items(~items.IsFolder & endsWith(items.Name, ".tif"), :);

localFilePath = client.downloadFile("/Documents/recording.tif", pwd);

driveItem = client.uploadFile("results.mat", "/Documents/results.mat");
driveItem = client.uploadFile("results.mat", "/Documents/results.mat", ConflictBehavior="replace");
```

### Staying logged in

A login yields a refresh token, which `onedrive.Client` redeems for access tokens without a new sign-in. In R2026a and later the refresh token is kept in the MATLAB vault as the secret `OneDriveSdkRefreshToken_<client ID>`, so a client created in a later MATLAB session is already logged in (`client.IsLoggedIn`). `client.logout()` removes the secret.

To keep the refresh token in memory only, create the client with `onedrive.Client(TokenStorage="memory")`.

### Errors

| Identifier | Meaning |
|---|---|
| `onedrive:Login:NotLoggedIn` | The client has no login. Call `login`. |
| `onedrive:Login:LoginExpired` | The identity platform no longer accepts the stored refresh token. Call `login`. |
| `onedrive:Login:AuthorizationFailed` | The sign-in in the browser ended with an error, for example because access was denied. |
| `onedrive:Login:Timeout` | The sign-in was not completed in time. |
| `onedrive:Login:TokenRequestFailed` | The identity platform refused a token request. The message holds its error code and description. |
| `onedrive:Graph:<code>` | Microsoft Graph answered with an error. `<code>` is the error code of Graph, for example `itemNotFound`. |
| `onedrive:Client:FileExists` | `downloadFile` found an existing local file and `Overwrite` is false. |

### Limits

- Only the OneDrive of the signed-in user is addressed. Shared drives and SharePoint document libraries are not.
- `listFolder` lists one folder. It does not descend into subfolders.
- A failed upload or download is not retried or resumed.
- Uploads and downloads show no progress.

## Contributing
Please see the [Contributing guidelines](.github/CONTRIBUTING.md) and the [Developer notes](.github/DeveloperNotes.md)

## License

This project is available under the MIT License. See the LICENSE file for details.

## Author

Eivind Hennestad (ehennestad@gmail.com)
