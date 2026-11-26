# Flutter FCM integration

Groovkin registers notification tokens only after an authenticated session is
available and notification permission is authorized or provisional.

## Backend contract

- `PUT /api/notifications/device-token`
- `DELETE /api/notifications/device-token`
- Both routes require the current Sanctum bearer session.
- Both requests use JSON: `{"device_token":"<FCM token>"}`.
- Success is `{status: true, data: null, message: string}`.
- Tokens are never read from user/profile response models or written to logs.

The backend supports **one FCM token per account**. Registering a new token
replaces that account's previous token. Claiming the same token for another
account moves ownership to the new account. This is not multi-device support;
the most recently registered installation receives notifications.

## Client lifecycle

- Login, verified signup, restored sessions, and role-token rotation sync the
  current FCM token through the authenticated PUT route.
- FCM token refreshes are serialized and re-check the current session and
  notification permission before registration.
- Logout attempts authenticated DELETE with a bounded timeout, then deletes
  the local Firebase token and clears local session state even when offline.
- Notification taps wait for navigation readiness, require an authenticated
  session, enforce role-specific routes, and reject stale, duplicate, invalid,
  or incomplete payloads.

## Device verification still required

Use authorized Android and iOS test devices to verify permission prompts,
foreground/background/terminated delivery, data-only background execution,
token rotation, tap routing for every backend payload type, logout while
offline, and account switching. Local automated tests do not prove real FCM or
APNs delivery.
