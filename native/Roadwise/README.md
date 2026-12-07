# RoadWit. for iPhone — Swift

Native iPhone client: SwiftUI, RealityKit, Keychain/LocalAuthentication, URLSession. No React Native runtime, Metro or JavaScript bundle is required. The existing Cloudflare Worker/D1 backend and API contracts stay shared. Android/Expo sources have been removed; existing migration compatibility for installed users is retained.

## Build

Open `Roadwise.xcodeproj`, select Roadwise and an iPhone/simulator, then Run. iOS 17+, portrait, iPhone only. Team `X5L3RQ5ZUS` and bundle identifier `com.anonymous.roadwise-app` match the existing device installation. Normal Xcode signing must remain enabled even for Simulator: unsigned builds cannot exercise Keychain correctly.

```sh
swift test --package-path native/Roadwise
python3 native/Roadwise/sync-content.py --check
xcodebuild -project native/Roadwise/Roadwise.xcodeproj -scheme Roadwise \
  -configuration Debug -sdk iphonesimulator -derivedDataPath /tmp/roadwise-swift build
```

`generate-project.rb` reproduces the checked-in project using the installed Ruby `xcodeproj` gem. Rerun after adding files. It does not download dependencies. `sync-content.py` copies the canonical source JSON and licensing notice byte-for-byte from `src/content`; `--check` detects drift. It never creates or rewrites questions.

## Migration

Updating the same app preserves its container. The first native launch requires signing in with the existing account, then enabling Face ID in Profile. Expo's Keychain format is deliberately not guessed or imported. Accounts and server progress remain on Cloudflare; no new registration is needed.

Native storage imports the matching RN per-account/guest progress key from the existing AsyncStorage manifest on first load. Imported content is validated before writing a separate native file. The old store is not deleted. Failure to read data stops loading rather than replacing it with an empty history. Guest history stays guest-only. Pending events retain IDs and upload in confirmed batches of five.

## Included behavior

- Login, registration, guest lesson, optional biometric lock on background, local logout with best-effort server revocation.
- Alternating Keychain slots; rotating refresh credentials are saved before an unlock is exposed. Refresh and biometric preference updates are serialized. Protected credentials use `biometryCurrentSet` and `WhenUnlockedThisDeviceOnly`.
- Seven Germany lessons, 14 source-backed authored exercises, choice/order/drawing plus accessible text alternative, mini-test, mistake review, XP/streak and per-account cloud sync.
- Native tabs/navigation, pinned lesson actions, theory split into steps, cold-start motion/haptic, dark mode, Dynamic Type, Reduce Motion and VoiceOver descriptions.
- Source-bound RealityKit/Canvas traffic scenes and sequential replay; the German learning route uses editable Blender art with native scrolling, checkpoints and car overlays. Reduce Motion retains static explanations.
- Authored category B courses for Germany, Belarus, Kazakhstan, Poland, Great Britain, Russia and Uzbekistan: 312 lessons and 1751 questions. These are RoadWit. drafts based on cited rules, not a certified complete official exam bank.
- Independent language/country onboarding after registration, editable in Profile; seven languages across all seven countries. Preferences are stored locally per account. Full translation assembly is gated on content validation; see `docs/localization.md`.
- 187 available Polish text questions from the existing official extract, original + fingerprint-checked unreviewed AI Russian translation. Seven held questions and media-dependent entries remain excluded. Session-only score, no false full-exam claim.
- Source API/cache for DE/KZ/PL/GB. Germany lesson content is gated on reviewed clause fingerprints. Other licensed/unconfirmed banks remain honestly unavailable.

## Known product limits

As in the existing test app: account recovery, email verification and account deletion are not implemented. Authored courses and AI translations require driving-instructor and language review; official exam banks are incomplete or unavailable. There is no StoreKit subscription or App Store release. Real-device biometric behavior and haptic feel need physical acceptance; simulator checks cannot prove those.
