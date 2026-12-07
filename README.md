# Roadwise (RoadWit.) for iPhone

An iOS app for learning another country's driving rules in a language you already know. Seven countries and seven interface languages, lessons linked to official sources, interactive road scenes, mistake review, learning goals and reminders. Accounts and progress sync through a Cloudflare Workers + D1 backend; Face ID protects the saved session, and a guest can try a lesson.

Status: in development.

This is a code-only public snapshot. The private working repository also holds the curriculum, question banks, translations and artwork; they are not published here because some sources have separate licensing terms. Without them the app builds but has no learning content.

## Stack

- iOS: Swift, SwiftUI, RealityKit, Keychain and LocalAuthentication, iOS 17+
- Backend: Cloudflare Workers, D1 (SQLite), Durable Objects for password hashing
- Tooling: Node.js scripts for source parsing and validation, Python and Swift scripts for localization and visuals

## Structure

| Folder | What is inside |
|---|---|
| `native/Roadwise/Core` | Models, progress, learning plan, routing and grading logic |
| `native/Roadwise/Sources` | SwiftUI screens, road scenes, account and sync services |
| `native/Roadwise/Tests` | Swift unit tests (grading, progress, sync, content validation) |
| `cloudflare` | Worker API: auth, accounts, progress, notebook, D1 migrations, tests |
| `auth-api`, `rules-api`, `shared` | Local API, official source parsers and shared validators with tests |
| `scripts` | Localization, visual coverage and build helpers |

## Testing

About 150 automated tests across Swift and Node:

```sh
swift test --package-path native/Roadwise
npm ci && npm test
```

The tests cover answer grading (including finger-drawn paths), progress and offline event sync, token rotation and revocation, account isolation, source parsing and content validation. UI and gesture behavior is checked manually on a physical iPhone.

---

Author: Dzmitry Ivanou, QA engineer. Development was done with AI coding agents under my design, review and testing.
