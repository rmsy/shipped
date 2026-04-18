# Family Controls Entitlement Request

Submit via Apple Developer Contact → Development → "Request entitlement" → Family Controls (Distribution).

## Status

| Step                                | Date | Notes |
| ----------------------------------- | ---- | ----- |
| Request submitted                   |      |       |
| Apple first response                |      |       |
| Clarifying questions answered       |      |       |
| Entitlement granted for development |      |       |
| Entitlement granted for App Store   |      |       |

## Submission template

Copy-paste below, adjust as needed before sending.

---

**App name**: Shipped
**Bundle ID**: `me.isaacmoore.shipped`
**Team ID**: (fill in)
**Entitlement**: `com.apple.developer.family-controls`
**Distribution**: Individual / TestFlight first; App Store later.

**Summary**

Shipped is a self-motivation app. A single user opts in via Individual Authorization
(iOS 16+) to shield their own selected distraction apps until they've met a daily
GitHub contribution goal they configured for themselves (commits, PRs closed, issues
closed, with include/exclude filters on organizations and repositories).

**How Family Controls is used**

- `AuthorizationCenter.shared.requestAuthorization(for: .individual)` — consenting user
  authorizes the app to manage Screen Time on their own device. No child-device or
  Family Sharing flow is used.
- `FamilyActivityPicker` — the user selects which apps to shield. The returned
  `FamilyActivitySelection` is persisted in an App Group container.
- `ManagedSettingsStore.shared.shield.applications` — applies a shield to exactly
  those app tokens; cleared when the user's daily GitHub goal is met.
- `DeviceActivityCenter` / `DeviceActivityMonitorExtension` — schedules a daily
  interval that resets the progress counter and re-applies the shield at the user's
  chosen reset time.
- `ShieldConfigurationExtension` / `ShieldActionExtension` — a custom shield UI that
  shows the user's live progress toward their own goal and lets them re-check it.

**Why the entitlement is necessary**

Shielding third-party apps and presenting a custom shield UI requires
`com.apple.developer.family-controls`. The app does not use any Family Controls
capability outside the user's own device and the user's own Individual Authorization.

**User data & privacy**

- No collection of another user's Screen Time data.
- No server-side storage of goals, filters, or contribution counts — those live only
  in the App Group on the user's device.
- The optional backend (Cloudflare Worker) stores only `(APNs device token ↔ GitHub
installation id)` pairs so it can forward GitHub webhook events to the user's own
  device as silent pushes. No user alert-notification permission is requested.

**Contact**: (fill in)
