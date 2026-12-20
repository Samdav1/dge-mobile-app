# DGE Mobile Application

## Architecture

The app follows feature-first organization with Clean Architecture boundaries:

```text
lib/
  app/
    config/
    theme/
  core/
    network/
    security/
  features/
    auth/
      data/
      domain/
      presentation/
packages/
  core_network/
  core_storage/
  design_system/
  feature_auth/
apps/
  main_app/
```

The app entry points are:

- `lib/main_dev.dart`
- `lib/main_staging.dart`
- `lib/main_prod.dart`
- `lib/main.dart`, which defaults to production

Use Riverpod for state and dependency injection. Presentation depends inward on domain
contracts. Domain code must not import Flutter or plugin packages.

## Running

```bash
flutter pub get
flutter run --flavor dev -t lib/main_dev.dart \
  --dart-define=API_BASE_URL=https://api.dev.example
```

Use the backend origin for `/auth/token`, or append `/v1` to use
`/v1/auth/token`. The login form sends its identifier as `username`. The
session parser expects a top-level `access_token` and `refresh_token` plus
either a numeric `expires_in` in seconds or a JWT access-token `exp` claim.
The OpenAPI export leaves the successful response schema empty, so confirm
this format against staging before release.

The backend requires `X-API-KEY`. If the backend owner designates a key for
public distribution, pass it as `DGE_PUBLIC_API_KEY`. Compile-time values
are extractable from the app. For a private key, point the app at a gateway
that adds the key on the server.

### Local browser preview with the Railway backend

Build the dev entry point with the loopback gateway URL and start the gateway
with the path to the backend environment file.

```bash
flutter build web --debug -t lib/main_dev.dart \
  --dart-define=API_BASE_URL=http://127.0.0.1:8766/backend/
python3 tool/local_auth_gateway.py --env-file /path/to/dge-tech/.env
```

Open `http://127.0.0.1:8766`. The gateway reads `API_KEY` from that file and
forwards requests to the configured Railway backend over HTTPS. The browser
receives the refresh token in a same-origin HttpOnly cookie.

## Environment configuration

The entry point selects the environment. If supplied, `APP_ENV` must match.
Use an HTTPS `API_BASE_URL` and pass build configuration with
`--dart-define` or `--dart-define-from-file`.

Production authentication requires two distinct SHA-256 leaf certificate
fingerprints in `TLS_PIN_PRIMARY` and `TLS_PIN_BACKUP`. The current plugin
checks these on a separate connection before Dio submits a request.
The architecture target is public-key pinning on the request connection.

Optional integrations use `SENTRY_DSN` for telemetry and
`RASP_WATCHER_EMAIL` with `ANDROID_SIGNING_HASH` or `IOS_BUNDLE_ID` and
`IOS_TEAM_ID` for runtime protection.

## Android flavors

```bash
flutter run -t lib/main_dev.dart --flavor dev --dart-define=API_BASE_URL=https://api.dev.example
flutter run -t lib/main_staging.dart --flavor staging --dart-define=API_BASE_URL=https://api.staging.example
flutter run -t lib/main_prod.dart --flavor prod --dart-define-from-file=config/prod.json
```

The flavors use:

- `com.dge.app.dev`
- `com.dge.app.staging`
- `com.dge.app`

Gradle enables the production release variant when CI provides
`DGE_ANDROID_KEYSTORE`, `DGE_ANDROID_STORE_PASSWORD`,
`DGE_ANDROID_KEY_ALIAS`, and `DGE_ANDROID_KEY_PASSWORD`. The development
release variant uses debug signing for CI smoke builds.

## iOS configurations

Use `ios/Flutter/dev.xcconfig`, `staging.xcconfig`, and `prod.xcconfig`. Create matching
Xcode schemes in Xcode and attach each scheme to the corresponding configuration and
bundle ID. Signing identities and provisioning profiles belong in CI or the local
developer keychain, never in source control.

## Security services

- The app keeps the session in Flutter Secure Storage and refreshes expired
  sessions when reopening the app. Sign-out calls the server revocation route
  before clearing local storage.
- The supplied backend supports a password token endpoint. Browser-based
  OAuth with PKCE requires a browser authorization endpoint and mobile
  redirect configuration. Biometrics and encrypted offline storage are
  architecture targets for later stages.

## Quality gates

```bash
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test --coverage
flutter test integration_test
```

CI enforces formatting, static analysis, tests, and an 80% domain coverage threshold.
Obfuscated release builds should retain symbol artifacts in `build/debug-symbols`.

## Delivery

GitHub Actions runs quality gates and a development APK build. Store deployment,
signing, staged rollout, and Sentry symbol uploads must be supplied through repository
environments and protected CI secrets. No signing key or store credential is stored in
this repository.

## Password recovery links

The app requests a reset email through `POST /auth/change_password_email`
and submits the new password through `PUT /auth/change_password`. The backend
must email an HTTPS link in the form
`https://<recovery-host>/reset-password?token=<URL-encoded-reset-token>`.

Build Flutter with `--dart-define=DGE_RESET_LINK_HOST=<recovery-host>`. On
Android, set the Gradle environment variable `DGE_RESET_LINK_HOST` to the same
host. On iOS, set the Runner build settings `DGE_RESET_LINK_HOST` and
`DGE_RESET_ENTITLEMENTS=Runner/Runner.entitlements`, and enable Associated
Domains for the provisioning profile. The host must serve the
Android Digital Asset Links and Apple App Site Association files for the
actual signing identities and app IDs. Use a reset page on that host as the
fallback for recipients without the app.

## Ecosystem catalog

The signed-in home reads approved services and service categories from the
configured API. Search and category filters are sent to the server. Highlights
use the upvotes on the loaded services, spotlights use their listed prices,
and provider ratings use their portfolio reviews. The catalog response does not
provide a currency for service prices or fields for Express availability and
completed booking counts.

Sending a request from a service detail posts a price negotiation with the
listed price converted to cents. The Jobs, Escrow, Wallet, Notifications, and
Service requests views show the corresponding backend lists.

The **Posted** tab lists open jobs with server-side search and location/category
filters. Job budgets are submitted in cents. **My Jobs** opens the Services
Portfolio, with owned listings, accepted service requests, and submitted jobs.
Service creation and edits use multipart requests. Dashboard statuses come
from the API. The supplied contract has no alert, pause/resume, boost, or
regional trending endpoints.

The Job Board detail sheet refreshes each listing from `GET /posted_jobs/{job_id}`.
The application sheet loads the signed-in user's approved services and submits a
bid in cents to `POST /price_negotiation/posted_job/{job_id}/bid`. Location filters,
including Near Me, use the server's job feed. Job cards show the poster, date,
payment method, image, and bid count where available. The DTO does not include the
job's location or a points deduction rule, so the app leaves those off the cards
and application message.

### Mobile navigation and layout

Use app bars with a clear screen title and back control for pushed screens.
Use bottom navigation for top-level sections and bottom sheets for contextual
actions. Omit breadcrumbs throughout the Flutter app.

Use web references for content and branding. Adapt the interaction to touch
screens, system safe areas, and the keyboard. Use wrapping or scrolling when
space is limited, and keep primary actions reachable on compact screens.

### Mobile drawers for Job Board flows

Use bottom drawers for details and actions that begin inside an existing tab.
Keep the originating tab, filters, and scroll position when the drawer closes.
On mobile, the drawer can expand to nearly full height. Keep the content
scrollable, account for the keyboard and system safe areas, and give users a
visible close or back control. The shared mobile header and bottom navigation
belong to the tab underneath the drawer.

| Entry point | Drawer content and actions | Status |
| --- | --- | --- |
| **Posted → open job** | Show the job image when available, bid count, category, budget, payment method, poster, date, and description. Open the application drawer from **Apply for This Job**. | Implemented |
| **Apply for This Job** | Select an approved service, enter a bid in NGN and an optional cover message, and submit. If no approved service is available, offer a link to service creation. | Implemented |
| **My Jobs → job in progress** | Show the contract status, escrow status and amount, timeline, provider details, and submitted work. Surface **Approve & Release**, **Dispute**, and **Request Refund** according to the user's role and the latest server state. | Implemented |
| **Submitted work → Submission Details** | Show the deliverable preview or attachment, submission message, timestamp, submission ID, and provider. Keep approval with the latest submission it applies to. | Implemented |

The post-award drawers load escrow and submissions from
`GET /escrow/escrows/{escrow_id}`. The app confirms each release, refund, or
dispute action and rereads escrow before submitting it. Controls appear for
the payer on held escrow. Release also requires the latest submission to
match the one being approved. The server authorizes the final operation.

Image deliverables have previews. Other HTTPS attachments can be copied as
links. The API contract has no request-revision action, and the sample dates,
amounts, and points-charge copy in the designs are illustrative.

My Jobs keeps four service workspace tabs. **My Services** lists owned services
and opens a service drawer. **Ongoing Jobs** shows active escrow workstreams.
**Submitted** opens deliverable drawers directly, and **Posted** shows only
the signed-in user's job posts. The main **Posted Jobs** tab remains the
public job board.

## Signed-in workspace

- **Inbox** searches conversations, filters unread messages, and finds
  recipients by username through the user directory. DGE user IDs still work
  when directory lookup is unavailable. The Inbox WebSocket refreshes threads
  and the conversation list as messages arrive. Opening a conversation clears
  its local unread mark and attempts server read receipts. Users can send text
  and HTTPS attachment links. The supplied API has no chat file-upload endpoint.
- **Negotiations** groups incoming and outgoing offers and refreshes them on
  chat WebSocket negotiation events. Recipients can accept, decline, or counter
  pending offers in mobile bottom sheets.
- **Wallet** loads balances and payment histories, displays deposit
  instructions, verifies bank accounts before saving them, and confirms
  withdrawal requests before submission.
- **Profile & Settings** supports profile edits, basic portfolio and driver
  details, KYC document submission, and uploads for portfolio media, vehicle
  photos and driver licenses.
- **DGE Rides** opens outside the main tabs. Both address fields suggest places
  while the rider types. Riders can preview and confirm their GPS pickup or drop
  a pin. Active rides show the driver marker, elapsed time, and road progress
  when a route is available. Completion and cancellation display a summary.
  Drivers can also open Google Maps to navigate to the next stop. Trip History
  lists rider and driver trips and supports rider reviews of completed rides.

### Google Maps for DGE Rides

Use restricted Google Maps Platform keys for each mobile app and environment.

- Android `devDebug` builds read the ignored `config/maps.dev.local.json`
  automatically. Explicit Dart defines take precedence. Rebuild the app after
  changing the file.
- Pass the mobile Maps SDK key in `DGE_GOOGLE_MAPS_KEY` via
  `--dart-define-from-file`. Android uses it in the manifest and iOS uses it
  when the app starts. Existing iOS Xcode key settings are also accepted.
- Pass a separate restricted mobile web service key in `DGE_GOOGLE_RIDES_KEY`
  for Places API (New), Geocoding API v4, and Routes API. Android reads the
  installed signing certificate's SHA-1. Restrict the key to the matching
  application ID and fingerprint. On iOS, restrict the key to the app's bundle
  ID. Verify that web service requests with mismatched identifiers are
  rejected before using the key. Use an authenticated server proxy if an API
  does not enforce mobile application restrictions.
- A build without the Google SDK key can use `DGE_MAP_TILE_URL` and
  `DGE_MAP_ATTRIBUTION` for pin selection. Set `DGE_MAP_DARK_TILE_URL` if the
  same provider offers a dark template. GPS pickup works independently of
  address lookup. Google autocomplete and route lookup use the mobile web
  service key. Without it, Android and iOS can look up addresses as the rider
  types using the device's location service. Include the city for more precise
  results. Street tiles and road directions still depend on the configured map
  providers.

### Inbox and Rides voice calls

Voice calls use the authenticated `/chat/ws` connection and the backend's
`/calls/calls/agora/token` endpoint. Configure `AGORA_APP_ID` and
`AGORA_APP_CERTIFICATE` on the backend. The certificate stays on the server.
Deploy the call signaling changes in the backend before testing a call from a
new ride conversation. To verify two-way audio, sign in to two Android or iOS
devices, open a shared Inbox conversation or assigned ride, and answer the call
while both apps are open. Microphone permission is requested when starting or
answering a call. Incoming calls are presented while the signed-in app is open.

### Live ride updates

The Rides screen also connects to the frontend's authenticated
`/chat/ws` endpoint and joins `driving_global`. It converts the configured
HTTPS API base to WSS, preserving its path prefix. Set the optional
`DGE_WS_BASE_URL` build value if the web frontend uses a separate socket
base. Enter the base before `/chat/ws`, using `wss://`. Live location events
move the active rider's assigned-driver marker. Trip lifecycle events
refresh the authoritative API record, and the periodic REST refresh is
available while reconnecting. Keep WebSocket query strings out of logs
because the server expects the access token there.

Pending assigned rides support fare counteroffers. Drivers submit a proposed
fare through the ride counter endpoint. The rider reviews the trip-scoped
WebSocket offer and confirms before calling the accept-counter endpoint.


### Hosted identity verification

The KYC tab reads the backend's active provider. For Sumsub on Android and
iOS it requests the short-lived SDK token from `POST /kyc/sumsub-token`,
renews it through the same endpoint, and refreshes the backend verification
status after the SDK closes. The SDK result alone does not mark an account
verified.

For MetaMap, or when native Sumsub is unavailable on the platform, set
`DGE_WEB_APP_URL` to the trusted HTTPS base of the DGE frontend. The app opens
`/dashboard/profile?tab=kyc` and the user signs in there. App tokens are never
appended to that URL. iOS builds use the Sumsub CocoaPods source in
`ios/Podfile`. Verify the SDK token and camera flow on a staging device.

### In-app ride directions

Set `DGE_RIDE_ROUTE_PATH` to a relative route path on the configured DGE API,
such as `routing/drive`. This proxy is a backend deployment dependency.
The app sends an authenticated POST with `origin` and `destination` objects,
each containing JSON number fields `latitude` and `longitude`. The proxy
returns OSRM Route JSON with GeoJSON geometry, route distance and duration,
and maneuver steps. An OSRM proxy can request `geometries=geojson`,
`overview=full`, and `steps=true` from its routing engine.

Drivers explicitly load directions to the next stop. The app sends one
position to request a route and uses subsequent GPS updates on-device to
highlight upcoming maneuvers. The view pauses GPS tracking when backgrounded.
Reload directions to request a new route. Google Maps remains available
independently of the proxy. Voice guidance and automatic rerouting are pending.


On the Flutter driver app, **Share live location** is available on an assigned
active ride. It asks for consent and foreground location access before sending
fresh GPS positions through `POST /drivers/ping`. It marks the driver unavailable
for new work while sharing. The app stops sharing when the driver turns it off,
leaves the ride screen, backgrounds the app, signs out, or the ride closes.

Verified drivers can open **Incoming Ride Request** from Rides after the socket
announces an assigned request. The app reloads the pending trip before accepting,
declining, or sending a fare counteroffer. Unassigned broadcast ride intents
stay outside this drawer.

Escrow confirmations open as bottom drawers. A release confirms the amount and
shows **Payment Released** in Job Details only after the backend reports the
released status.
# dge-mobile-app

See [Ecosystem scaling and ranking](docs/ecosystem-scale.md) for the mobile paging strategy, ranking rules, backend contracts and capacity checks.

See [Posted Jobs scaling](docs/posted-jobs-scale.md) for feed rendering and the backend pagination and bid-count migration.

See [Driving scaling](docs/driving-scale.md) for driver discovery, dispatch, tracking and capacity checks.

See [Mobile account settings](docs/account-settings.md) for Google OAuth configuration, verification and notification preference requirements.
