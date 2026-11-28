# Thaiseva Rider

Flutter + Riverpod app for Thaiseva **Food delivery riders** and **Taxi & Van drivers**.
One Firebase login; each module is enabled by its own backend.

| Module | Callable | Region | Contract |
|---|---|---|---|
| Food delivery + Food Support chat | `foodRiderPortal` | `asia-southeast1` | `thaiseva-food-portal/docs/RIDER_APP_INTEGRATION.md` |
| Taxi & Van trips | `transportRiderPortal` | `asia-east2` | `Thaiseva-Admin/docs/RIDER_APP_TAXI_VAN_INTEGRATION.md` |
| Taxi Rider Chat | `taxiRiderChat` | `asia-east2` | same |

The app never reads or writes Firestore/Storage directly. Everything goes through these callables.

## Folder structure (same as `food_app`)

```
lib/
  main.dart                 Firebase, App Check, notifications bootstrap
  firebase_options.dart
  app/                      app.dart (AuthGate), app_services.dart (DI root), home_shell.dart (tabs, polling, push routing)
  core/
    config/                 AppConfig: regions, callables, intervals, quick issues
    network/                api_client.dart (Callable + RiderApi), connectivity_provider.dart
    storage/                pending_store.dart: persisted request IDs for safe retries
    theme/                  Thaiseva navy #0A2A66 + orange #FF9F2E
    utils/                  formatters, launchers (call/maps), photo_picker
    widgets/                AppCard, SectionCard, StatusPill, SlideToConfirm, feedback views
  features/<feature>/{model,screen,service,widget}
    auth/                   login, password reset, blocked account, session resolution
    home/                   availability (Available / Busy / Offline), stats, sync indicator
    food_delivery/          FoodJob, DeliveryController (acknowledge → pickup → COD → photo → complete)
    transport/              Trip, paged trip lists, TripActionController (versioned, idempotent)
    chat/                   Food Support + Taxi Rider Chat, "/" attach, photos/files, retries
    history/                completed work + cash summary / settlement history
    profile/                rider details, service status, support, logout
    notifications/          FCM register/unregister with both backends, foreground alerts, tap routing
```

State is Riverpod 3 (`Notifier`, `AsyncNotifier`, families). Services are created once in `AppServices` and read through providers, so tests can override them.

## Setup

1. **Register the rider app in Firebase** (project `gothai-ffea1`). The current `firebase_options.dart` temporarily reuses the Partner app's IDs so sign-in and API calls work in development. Before testing push or App Check on real devices:
   ```sh
   flutterfire configure --project=gothai-ffea1 --platforms=android,ios \
     --android-package-name=com.thaiseva.rider --ios-bundle-id=com.thaiseva.rider
   ```
2. **App Check**: Food callables enforce App Check by default.
   - **APK for any device (sideloaded):** `scripts/build_apk.sh` builds a release APK with the shared token from `config/app_check.json` (gitignored). Register that token once in Firebase Console → App Check → `com.thaiseva.rider` → Manage debug tokens. Every install then passes App Check.
   - **Play Store builds:** build without the token (`flutter build appbundle`). Play Integrity is then used.
   - Rotate the shared token if an APK leaks: delete it in the console, put a new UUID in `config/app_check.json`, rebuild.
3. **iOS push**: enable Push Notifications + Background Modes in Xcode and upload the APNs key to Firebase.
4. `flutter pub get && flutter run`

## Reliability rules implemented

- No critical action shows success until the server confirms it.
- `requestId` / `messageId` / `idempotencyKey` are persisted before sending and reused on retry (survives restart).
- Trip actions carry `assignmentVersion`. Stale versions refresh and drop queued actions; they are never replayed.
- COD amounts and trip cash amounts always come from the server and can't be edited.
- An uploaded-but-unattached proof photo path is kept, so a retry only re-attaches it.
- Push is a refresh hint only, deduplicated by `eventId` / order / message. Data refreshes on resume and by polling while visible.
- A `permission-denied` on one module disables only that module.

## Backend gaps (Food) — the app works around these today

The requirements doc asks for a few things `foodRiderPortal` doesn't support yet:

| Requirement | Current app behaviour | Suggested backend change |
|---|---|---|
| Unable to Take Assignment + reason | Sends an order-linked Rider Chat message to Food admin | `decline` action → reassignment queue |
| Report Problem | Order-linked Rider Chat message | `reportIssue` action |
| One active delivery per rider (atomic) | Blocked in the app only | Transactional check in `status: accepted` |
| Items & quantities, restaurant phone, assignment time | Shown when present in `jobs` (not returned today) | Add `items`, `restaurantPhone`, `assignedAt` to `riderJob()` |
| Rider profile (phone, vehicle) | Name/email from Auth; phone from transport profile | `profile` action |
| Read receipts / older messages | Unread tracked on device; latest 60 messages | Read state + pagination |
| Food-ready / cancel push | Polling every 12 s on the job screen | Push on `Ready for pickup` |
