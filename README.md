# ChatConnect

ChatConnect is a 1-on-1 real-time messaging Android application built with **Flutter**, **Riverpod**, **GoRouter**, and a **strict zero-cost Firebase Spark-plan architecture** (Firebase Authentication, Cloud Firestore, and Firebase Realtime Database).

---

## Implemented Features

1. **Email & Password Authentication**: Registration, sign-in, logout, password reset, and session persistence.
2. **User Profiles with Unique Usernames**: Display name, case-insensitive unique `@username`, bio (`about`), and customizable initials-based avatar color.
3. **Username-Based User Discovery**: Exact case-insensitive `@username` lookup via `usernames/{normalizedUsername}` and `publicProfiles/{uid}` without exposing private email addresses.
4. **Initials-Based Profile Avatars**: Deterministic initials computation with customizable palette colors and live online indicator dot.
5. **1-on-1 Real-Time Messaging**: Deterministic `chats/{uidA_uidB}` threads, optimistic sending, retry on failure, and paginated message history (25 messages per page).
6. **Message Statuses**: `sent`, `delivered`, and `read` receipt transitions enforced by Firestore security rules.
7. **Unread Message Counts**: Per-participant unread counters (`unreadCounts.{uid}`) incremented on send and reset to `0` by the recipient on read.
8. **Online Status**: Multi-device connection tracking in Firebase Realtime Database (`presence/{uid}/connections/{connectionId}`).
9. **Last Seen**: Server-timestamped `lastSeen` updated via `onDisconnect()` and clean sign-out.
10. **Typing Indicators**: Debounced per-chat typing state in Realtime Database (`typing/{chatId}/{uid}`) with `onDisconnect().remove()`.

---

## Project Architecture

ChatConnect follows a **feature-first clean architecture** with Riverpod state management:

- **`domain/`**: Immutable models, state classes, and repository interfaces.
- **`data/`**: Firebase data sources (`FirebaseAuth`, `FirebaseFirestore`, `FirebaseDatabase`) and repository implementations returning `AppResult<T>` (`AppSuccess` / `AppError`).
- **`presentation/`**: Riverpod `Notifier` / `StreamProvider` controllers and Material 3 UI screens.
- **`core/`**: Theme, `GoRouter` navigation & auth/profile guards, Firebase initialization, constants, and debug-only logger.
- **`shared/`**: Reusable UI widgets (`UserAvatar`, `MessageBubble`, `ChatListTile`, `AppButton`, `AppTextField`, etc.) and shared models.

---

## Folder Structure

```text
lib/
├── app.dart
├── main.dart
├── firebase_options.dart
├── core/
│   ├── constants/          # AppConstants, RouteConstants
│   ├── router/             # GoRouter configuration & auth/profile redirect guards
│   ├── services/           # FirebaseService & SDK providers
│   ├── theme/              # Light/Dark Material 3 theme & ThemeMode provider
│   └── utils/              # AppResult<T>, AppFailure, AppLogger
├── features/
│   ├── auth/               # Email/password auth, splash, profile setup
│   ├── chats/              # Conversation list, 1-on-1 thread, pagination, receipts
│   ├── presence/           # RTDB multi-device presence, last seen, typing debouncer
│   ├── profile/            # Private/public profile management & username validation
│   ├── settings/           # Theme selector, account links, sign out
│   └── users/              # Exact username discovery & public profile view
└── shared/
    ├── models/             # AppUser, ChatPreview
    └── widgets/            # Reusable UI components
```

---

## Firebase Setup (Spark Plan / Zero-Cost)

ChatConnect uses **only** Firebase Spark-tier services:
- **Firebase Authentication** (Email/Password provider)
- **Cloud Firestore** (Free Spark quota)
- **Firebase Realtime Database** (Free Spark quota)

No Blaze plan, Cloud Functions, Cloud Storage, FCM push notifications, or paid APIs are required.

### Console & Configuration Checklist

1. In Firebase Console for project `chatconnect-caf73`:
   - Enable **Authentication → Sign-in method → Email/Password**.
   - Create a **Cloud Firestore** database.
   - Create a **Realtime Database** instance.
2. **Important**: After enabling Realtime Database in Firebase Console, re-run `flutterfire configure` (or download the updated `android/app/google-services.json`) so `firebase_url` / `databaseURL` is included in `google-services.json` and `lib/firebase_options.dart`.
3. Deploy security rules:
   ```bash
   firebase deploy --only firestore:rules,database
   ```

---

## Firestore Collections

- **`users/{uid}`** *(Owner-only `get`, no `list` or `delete`)*
  - `uid`, `name`, `username`, `normalizedUsername`, `email` (immutable), `about`, `avatarInitials`, `avatarColorValue`, `createdAt`, `updatedAt`
- **`publicProfiles/{uid}`** *(Authenticated `get`, no `list` or `delete`; no PII/email)*
  - `uid`, `name`, `username`, `normalizedUsername`, `about`, `avatarInitials`, `avatarColorValue`, `createdAt`, `updatedAt`
- **`usernames/{normalizedUsername}`** *(Authenticated `get`, no `list`; immutable `update`)*
  - `uid`, `username`, `createdAt`
- **`chats/{chatId}`** *(Participant-only `read`/`create`/`update`, no `delete`; `chatId = sortedUid0_sortedUid1`)*
  - `participants` (`[uid0, uid1]` sorted), `unreadCounts` (`{uid0: int, uid1: int}`), `lastMessage`, `lastMessageAt`, `lastMessageSenderId`, `createdAt`, `updatedAt`
- **`chats/{chatId}/messages/{messageId}`** *(Participant-only `read`/`create`; recipient-only status `update`; no `delete`)*
  - `messageId`, `senderId`, `text` (1–4000 chars), `messageType` (`'text'`), `status` (`'sent' | 'delivered' | 'read'`), `createdAt`, `deliveredAt`, `readAt`

---

## Realtime Database Structure

```json
{
  "presence": {
    "<uid>": {
      "connections": {
        "<connectionId>": true
      },
      "lastSeen": 1700000000000
    }
  },
  "typing": {
    "<chatId>": {
      "<uid>": true
    }
  }
}
```

---

## Security Rules Summary

- **Firestore (`firestore.rules`)**:
  - Default deny on all unmatched paths.
  - Private `users/{uid}` is strictly owner-only; `email` is immutable and must match `request.auth.token.email`.
  - `publicProfiles/{uid}` and `usernames/{normalizedUsername}` forbid `list` queries to prevent user enumeration.
  - `chats/{chatId}` enforces deterministic sorted participant IDs and restricts `unreadCounts` updates so users can only reset their own count to `0` or increment the peer's count by `1` when sending a message.
  - `messages/{messageId}` enforces `senderId == request.auth.uid` on create, immutability of message content, and recipient-only `sent -> delivered -> read` transitions.
- **Realtime Database (`database.rules.json`)**:
  - Default deny at root.
  - `presence/$uid` is readable by authenticated users, writable only by `$uid`, with `lastSeen <= now`.
  - `typing/$chatId/$uid` is readable only by participants of `$chatId` and writable only by `$uid` when participating in `$chatId`.

---

## Key Flows

### Authentication Flow
1. `SplashScreen` waits for `AuthController` and `ProfileController` initialization.
2. Unauthenticated users are routed by `GoRouter` to `EmailAuthScreen` (sign in, register, or password reset).
3. Authenticated users without a `users/{uid}` document are routed to `ProfileSetupScreen` to claim a unique username in a Firestore transaction.
4. Once `ProfileStatus.ready`, users land on `ChatsScreen`.

### Messaging Flow
1. Opening a chat creates (if needed) `chats/{uidA_uidB}` and subscribes to the latest 25 messages ordered by `createdAt` descending.
2. Sending a message creates an optimistic bubble, writes the message + updates `chats/{chatId}` (`lastMessage`, `unreadCounts.{peerUid} + 1`) in a Firestore `WriteBatch`.
3. `chatListProvider` acknowledges delivery (`sent -> delivered`) for inactive threads; `ChatThreadController` marks incoming messages `read` and resets `unreadCounts.{currentUid}` to `0` when the thread is open.

### Presence Flow
1. `presenceSessionProvider` starts `RtdbPresenceDataSource` when authenticated.
2. On `.info/connected`, a unique `connections/{connectionId}` node is written with `onDisconnect().remove()` and `lastSeen` `onDisconnect().set(ServerValue.timestamp)`.
3. On explicit sign-out, `AuthController.signOut()` stops presence while auth credentials are still valid, then signs out of Firebase Auth.

---

## Local Development Setup

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

---

## Android APK Build Instructions

- **Debug APK**:
  ```bash
  flutter build apk --debug
  ```
- **Release APK** (uses `android/key.properties` if present, otherwise falls back to debug signing for local verification):
  ```bash
  flutter build apk --release
  ```
  Output: `build/app/outputs/flutter-apk/app-release.apk`

For distribution signing, create `android/key.properties` (excluded from Git via `.gitignore`):
```properties
storePassword=<store-password>
keyPassword=<key-password>
keyAlias=<key-alias>
storeFile=<path-to-keystore.jks>
```

---

## Known Limitations

- **Client-Managed Presence**: Online/offline detection relies on RTDB WebSocket `.info/connected` and `onDisconnect()`. Force-killing the app or abrupt network loss may take a brief timeout before the RTDB server marks the user offline.
- **No Push Notifications**: FCM and notification-triggering backends are intentionally excluded in this phase.
- **Exact Username Search**: Without Cloud Functions or third-party search, discovery uses exact case-insensitive `@username` lookup to preserve Spark-tier compatibility and prevent user enumeration.
- **Client-Side Batching**: Without Cloud Functions, conversation metadata (`lastMessage`, `unreadCounts`) is updated atomically by the client in a Firestore `WriteBatch`.
