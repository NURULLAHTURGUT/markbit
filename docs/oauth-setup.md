# OAuth setup

> **Coming soon:** one-click sign-in with Google and Microsoft is not available yet, and the released apps do not include a client for either. Until then, add Google Calendar with its **Secret iCal address** and Outlook with a **Published ICS link**, or follow the steps below to use your own client.

Google Calendar, Microsoft calendars, and MCP connectors open sign-in in your browser. They use an authorization code with PKCE and return through a local loopback address. Calendar account tokens, CalDAV passwords, and MCP credentials go in the operating system's secure credential store.

## Google Calendar

1. Create a Google Cloud project and enable the Google Calendar API. [Google Cloud console](https://console.cloud.google.com/)
2. In Google Auth Platform, configure Branding, Audience, and Data Access. Use the External audience for personal Google Accounts and add your accounts as test users while the app is in Testing.
3. Register a **Desktop app** OAuth client and save its client ID and desktop client secret. Markbit uses `http://127.0.0.1:<port>/oauth2/callback` on a dynamically assigned loopback port. [Google desktop OAuth guide](https://developers.google.com/identity/protocols/oauth2/native-app)
4. In **Settings > Integrations > Google Calendar > Your account**, choose **Use your own OAuth client** and enter the credentials. This also works in the released apps. In your own build you can configure the client at build time instead.

Sign-in requests `openid`, `email`, and `https://www.googleapis.com/auth/calendar.readonly`. Selecting a writable Google calendar as a task destination prompts for `https://www.googleapis.com/auth/calendar.events` if needed. Include that scope in Data Access if you plan to send tasks. Before distributing a build with a bundled client, check Google's verification requirements for the Calendar scopes. [Google verification guidance](https://support.google.com/cloud/answer/9110914)

You can also use **Secret iCal address** in the Google Calendar connection to subscribe to a read-only feed. Treat that URL as a credential.

## Outlook and Microsoft 365

1. Register an application for accounts in any organizational directory and personal Microsoft accounts. Copy its **Application (client) ID**. [Microsoft Entra admin center](https://entra.microsoft.com/)
2. Add the **Mobile and desktop applications** platform and register `http://localhost` as the redirect URI. Markbit uses a dynamic loopback port and the root path. Enable **Allow public client flows** under **Advanced settings**. [Microsoft desktop app registration](https://learn.microsoft.com/en-us/entra/identity-platform/scenario-desktop-app-configuration)
3. Add the delegated Microsoft Graph permissions `User.Read` and `Calendars.Read`. Markbit also requests `offline_access` to refresh the session. [Microsoft authorization code flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow)
4. Supply `MARKBIT_MICROSOFT_CLIENT_ID` when building the app, then select **Your Microsoft account** in the Outlook connection under **Settings > Integrations**. Microsoft sign-in uses the client ID alone.

Markbit reads Outlook events and calendars. **Published ICS link** is available in builds without a Microsoft client ID.

## Optional build settings

Build or run the desktop app with the applicable defines. This Windows example uses PowerShell environment variables.

```powershell
flutter build windows `
  "--dart-define=MARKBIT_GOOGLE_CLIENT_ID=$env:MARKBIT_GOOGLE_CLIENT_ID" `
  "--dart-define=MARKBIT_GOOGLE_CLIENT_SECRET=$env:MARKBIT_GOOGLE_CLIENT_SECRET" `
  "--dart-define=MARKBIT_MICROSOFT_CLIENT_ID=$env:MARKBIT_MICROSOFT_CLIENT_ID"
```

Omit the values for providers you do not bundle. For CI, map protected secrets to these variables in the build step. Keep downloaded credential files out of source control and avoid printing credentials in logs. Values supplied through `--dart-define` are recoverable from distributed binaries, so use desktop OAuth client credentials only.

## MCP connectors

Open **Settings > Connectors**, select a catalogue entry or add a custom MCP server, then connect. Use HTTPS for remote servers. HTTP is accepted for local loopback servers.

For servers that request OAuth, Markbit discovers the authorization endpoints from server metadata and dynamically registers a public client when needed. Browser sign-in requires support for PKCE S256 and the loopback redirect `http://127.0.0.1:<port>/callback`. If the service does not support that flow, use a personal access token when the service offers one. Public connectors that allow anonymous access can connect directly. MCP sign-in does not use the calendar build defines.

You can disable individual tools or review their approvals in the connector's details. In the AI composer, `@`-mention a connected service to limit the message to that connector's tools.

## Other calendar connections

iCloud Calendar connects over CalDAV with an Apple Account app-specific password. Other CalDAV providers require an HTTPS server URL and the credentials supplied by the provider. You can also add an iCal or ICS subscription in **Settings > Integrations**. [Apple app-specific passwords](https://support.apple.com/en-us/102654)
