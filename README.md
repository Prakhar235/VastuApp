# Vastu Talks (iOS)

The iOS version of the Vastu Talks app — same screens, same features and
the same backend as the Android app (`../VastuTalks 25`), so Android and iOS
users can call each other. This folder is separate from the Android project.

- SwiftUI, iOS 16+, iPhone (portrait)
- Firebase (Auth, Firestore, Functions, Messaging) — Swift Package Manager, pinned to 10.29.0
- Agora RTC 4.5.1 for real video/audio calls — same engine version as Android
- Design pass to match "Vastu Talks (Make)": Poppins, onboarding, Home (Anayra card,
  Experts / Posts / Vastu Store), Profile with wallet and history, article writer
- Sign-in by email with verification, forgot password, and a separate expert sign-in;
  experts get the **Partner app** (online switch, today's numbers, consultations,
  earnings with UPI withdrawals, working hours, incoming-request sheet)
- **Wallet** topped up through Apple In-App Purchase (consumables `wallet_500`,
  `wallet_1000`, `wallet_2000`, `wallet_5000`), verified by the `verifyApplePurchase`
  Cloud Function into the same wallet as Android's Google Play top-ups. Expert calls
  and Anayra (after her free minutes each day) are billed per minute on the server
- Calls with experts: pre-session sheet (rate, balance, "Share my Anayra report"),
  low-balance warning, cut-off when the wallet runs out, rating afterwards and the
  expert's remedies summary
- **Anayra**, the AI Vastu guide, in English or Hindi: a text chat with a free-minutes
  bar, quick prompts, voice notes (recorded, transcribed, and her replies read aloud),
  the classical texts behind each answer plus "Show web sources" (OpenAI web search),
  thumbs up/down and "Report this answer" (Firestore `answerReports`). She marks her
  suggestions right on shared photos and videos, and a **home scan** (a video
  walk-through with the live compass, or an uploaded video/photo) gives a score,
  numbered findings, fixes and a zone map. Her voice call is hidden for now
  (`AnanyaAgent.callEnabled`), as on Android
- Search on Home, notifications (including "expert is online now"), and one-to-one chat

Builds with Xcode 14.2 or newer.

## How to open
1. Open `VastuTalks.xcodeproj` in Xcode. It downloads the Swift packages on
   first open (Agora and Firebase are large — give it a few minutes).
2. Add your Firebase config (below), and optionally the OpenAI key.
3. Pick an iPhone simulator or your phone and press Run.

To run on a real iPhone, select the **VastuTalks** target → *Signing & Capabilities*
and choose your Team.

## Firebase config (required)
1. In the [Firebase Console](https://console.firebase.google.com/), open the
   **same project** the Android app uses → Project settings → **Add app → iOS**,
   with bundle ID `com.vastucompany.vastutalks` (`com.vastutalks.app` is taken on the App Store side).
2. Download `GoogleService-Info.plist` and put it at
   `VastuTalks/GoogleService-Info.plist` (next to the `App` and `UI` folders).
   Keep it out of git, like `google-services.json` on Android.
3. Rebuild. Without it the app shows a "Firebase isn't set up yet" screen
   instead of crashing.

Email/password auth, Firestore rules and the Cloud Functions are shared with
Android — nothing else to set up for them.

## Anayra's OpenAI key (optional)
Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` (keep it out of git)
and set `OPENAI_API_KEY`. Without it Anayra answers with canned replies, like the
Android app without `OPENAI_API_KEY`. As on Android, a key built into the app can
be extracted — route it through a Cloud Function before shipping.

## Incoming-call ringing (push notifications)
Experts' phones ring through Firebase Cloud Messaging, like on Android:
1. You need a **paid Apple Developer account** (push isn't available on a free
   Personal Team).
2. In the Apple Developer portal create an **APNs key**, then upload it in
   Firebase Console → Project settings → Cloud Messaging → Apple app configuration.
3. iPhones only show pushes that carry a visible alert; the shared Cloud Functions
   (in `../VastuTalks 25/functions`) already include the `apns` blocks for that.
   Android ignores them.

Each phone's push token belongs to the account signed in on it: signing in with a
different account replaces the token, and signing out unlinks it. Pushes carry
`toUid`, and the app drops ones meant for another account while it's open. (A
banner that arrives while the app is closed is shown by iOS itself and can't be
filtered, but tapping one meant for another account does nothing.)

The iPhone shows an "Incoming video/audio call" banner with sound; tapping it
opens the full-screen Accept/Decline screen. With the app open on Home, experts
also see the live incoming-call card, same as Android.

**Signing with a free Personal Team?** Delete the `aps-environment` entry from
`Config/VastuTalks.entitlements`, or Xcode won't sign the app. Everything except
ringing works.

## Where the AI call files go
Each call with Anayra is saved as it happens to the app's
`Documents/AgentCalls/<call time>/` folder (transcript, board drawings, photos,
videos), which shows in the **Files** app under *On My iPhone › Vastu Talks*.
Drawings, photos and videos are also added to the photo library.

## Differences from Android
- **Ringing:** iOS can't show a full-screen call over the lock screen without
  CallKit + VoIP pushes (which FCM can't send). It shows a notification banner
  with sound instead.
- **Camera direction:** the compass maths is the same, using CoreMotion. Every
  iPhone has a compass, so Android's direction picker for compass-less phones
  isn't needed.
- **Wallet:** App Store in-app purchase instead of Google Play Billing (same wallet).
- **Caller's call history:** on Android the caller's history entry stores
  `call-<callId>` as the expert ID. iOS stores the expert's real uid, so the
  in-call screen shows the expert's proper profile picture.

## Light status bar on dark screens
`Config/Info.plist` turns off per-screen status-bar control
(`UIViewControllerBasedStatusBarAppearance = NO`), and the dark screens switch the
icons to light while they're showing (`darkScreenStatusBar()`).

## Changing the project
The `.xcodeproj` is generated from `project.yml` with
[XcodeGen](https://github.com/yonaskolb/XcodeGen). After editing `project.yml`,
run `xcodegen generate` in this folder. Adding new Swift files under
`VastuTalks/` also needs a regenerate (or add them in Xcode as usual).
Homebrew can't build XcodeGen on macOS 12, so on that Mac add new files in Xcode.

## App Store wallet setup
1. In App Store Connect create four **consumable** in-app purchases with product IDs
   `wallet_500`, `wallet_1000`, `wallet_2000` and `wallet_5000` (₹500 … ₹5000).
2. Put the app's numeric Apple ID (App Store Connect → App Information) in
   `APPLE_APP_ID` in `../VastuTalks 25/functions/billing.js`, then deploy the functions.
   Until then sandbox purchases verify, but production ones are refused.
