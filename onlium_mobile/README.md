# Onlium Mobile

Flutter portal for student and instructor accounts. Administrator accounts are
directed to the web portal.

## API setup

The app selects localhost for web/desktop and the Android emulator host for
Android. Override the API origin for a physical device or another environment:

```powershell
flutter run --dart-define=ONLIUM_API_BASE_URL=https://<api-host>:7164
```

This client connects to the existing API at
`C:\Users\Ehron\source\repos\Onlium.API\Onlium.API\Onlium.API`. The mobile app
does not install or modify API database schema. Use the API's configured
development URL (`https://localhost:7164`) on desktop; set
`ONLIUM_API_BASE_URL` when using a physical device or another environment.

Administrator and moderator workflows remain web-only. The mobile app supports
student and instructor roles.
