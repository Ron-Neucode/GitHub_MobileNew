# Onlium Mobile

Flutter portal for student and instructor accounts. Administrator accounts are
directed to the web portal.

## API setup

The app connects to the API project at
`C:\Users\Ehron\source\repos\Onlium-New-API\Onlium-New-API`.
During debug, web/desktop and the iOS simulator use
`http://localhost:5027`; the Android emulator uses `http://10.0.2.2:5027`.
The Android cleartext exception is limited to that emulator host and debug
builds. The API's local Swagger endpoint was verified at
`http://localhost:5027/swagger/index.html`.

For a physical device or deployed environment, use a reachable HTTPS API origin:

```powershell
flutter run `
  --dart-define=ONLIUM_API_BASE_URL=https://<api-host> `
  --dart-define=TICKETDESK_BASE_URL=https://<ticketdesk-host>
```

Non-debug builds require `ONLIUM_API_BASE_URL` and reject non-HTTPS origins.
Never use an HTTP URL for a deployed API. Flutter web deployments also require
the app origin to be allowed by the API's CORS configuration.

The instructor issue-report screen uses the API's helpdesk proxy for tickets,
replies, and notifications. Set `TICKETDESK_BASE_URL` to enable its single-use
TicketDesk sign-in button; the URL must be an HTTPS origin outside debug builds.
On Android and iOS, TicketDesk opens in an in-app browser; on Flutter web, the
sign-in form is submitted to TicketDesk in the current tab.

Administrator and moderator workflows remain web-only. The mobile app supports
student and instructor roles.
