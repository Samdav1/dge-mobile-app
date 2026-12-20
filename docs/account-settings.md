# Mobile account settings

## Google sign-in and sign-up

Android and iOS use Flutter’s official Google Sign-In SDK to obtain an ID token through the device account picker. Flutter exchanges the token with DGE. New users use the signup endpoint first, then the login endpoint to obtain a refreshable session. The app passes the optional referral code only during signup. Signup requires agreement to the existing terms.

- Pass the public web/server OAuth client ID as `DGE_GOOGLE_SERVER_CLIENT_ID`. It must match the backend's `GOOGLE_CLIENT_ID`. A local build can pass the ignored `config/google-auth.dev.local.json` using `--dart-define-from-file`. An OAuth client secret belongs on the server and is never needed by the app.
- Android needs an OAuth registration for each app ID and signing certificate used to install it, including the dev package and its debug signing certificate.
- iOS needs `DGE_GOOGLE_IOS_CLIENT_ID` as a Dart define. Set `DGE_GOOGLE_IOS_REVERSED_CLIENT_ID` for the selected Xcode configuration, for example in the ignored `ios/Flutter/GoogleAuth.local.xcconfig`. It must match the reverse client ID registered for that bundle. Check that the resolved scheme is present in the built Info.plist.
- Mobile Google sign-in is independent of the Maps keys. Flutter web requires the SDK-rendered web button and a web session exchange, which are separate work. Confirm App Store Review Guideline 4.8 for the iOS login options before release.

[Flutter Google Sign-In setup](https://pub.dev/packages/google_sign_in) · [iOS SDK configuration](https://pub.dev/packages/google_sign_in_ios) · [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)

## Email verification and portfolio uploads

After an explicit login, the app reads `users/me`. It offers to resend the email link only when the backend reports an unverified address. Google accounts follow the same exemption as the web app and backend. Cancel dismisses the reminder for the current login. Profile & Settings retains the email status and allows resending or rechecking. The email button uses `POST users/send_email_token` and the existing email link handles verification.

Portfolio progress comes from bytes sent by the multipart request. At 100% the app waits for the server's response before marking the upload complete. The portfolio list refreshes after the completion sheet closes.

## Backend work for user notification preferences

The backend has notification flags for administrators. Its customer notifications API lists, marks as read and deletes messages. It lacks a signed-in customer preference endpoint and delivery rules for those preferences. Keep the eventual screen under Profile & Settings → Notifications once the server can enforce the user's choices.

1. Add user-scoped read and update endpoints for categories such as chat, jobs and bids, rides, wallet and escrow, account alerts and optional promotions. Define push, email and in-app behavior independently.
2. Enforce preferences at each delivery path. Define which important account notices are required and how they remain available to users. Keep administrator defaults separate from personal choices.
3. Keep iOS notification authorization separate from category choices. Optional marketing push needs clear in-app consent and a way to opt out. Users should still be able to use the app with system push disabled. Test the sender after a toggle is saved, including a second device and a user who declined push permission.

[Apple App Review Guidelines, section 4.5.4](https://developer.apple.com/app-store/review/guidelines/#apple-services)

## Notification inbox and badge

The mobile badge and inbox share one signed-in feed. New notifications published on the account WebSocket appear immediately and are deduplicated by ID. The app reconciles with the API when the connection returns, when the app resumes, and when the inbox opens. The 10-second foreground refresh also picks up notifications the backend stores without broadcasting. The current API returns the entire list, so the app counts unread items locally and shows 99+ for larger counts. Read and delete actions update the badge after the server confirms the change. The inbox only sends actions for notifications received for that account.

As notification volume grows, add a lightweight unread-count endpoint and paginate the inbox. Publish each persisted notification to the account across backend instances so delivery is immediate regardless of which worker holds the WebSocket. Enforce authenticated ownership in the backend mutation handlers for marking a notification read or deleting it.
