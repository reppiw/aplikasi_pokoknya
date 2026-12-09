# Koboted — Technical & Architecture Documentation

This document provides the complete technical specification for **Koboted** (`aplikasi_pokoknya`), a spatial social hub built with **Flutter**, **Flame**, **Riverpod**, **Firebase**, and **Cloudflare Workers**.

---

## Table of Contents

1. [System Architecture](#1-system-architecture)
2. [Authentication & Username System](#2-authentication--username-system)
3. [Firestore Data Model & Collections](#3-firestore-data-model--collections)
4. [Security Rules & Indexes](#4-security-rules--indexes)
5. [2D Virtual Office Engine (Flame)](#5-2d-virtual-office-engine-flame)
6. [Room Editor & AI Layout Generation](#6-room-editor--ai-layout-generation)
7. [Targeted Room Pings & Push Notifications (FCM)](#7-targeted-room-pings--push-notifications-fcm)
8. [Social Features: Groups, Friends & Chat](#8-social-features-groups-friends--chat)
9. [Backend API Reference (Cloudflare Workers)](#9-backend-api-reference-cloudflare-workers)
10. [UI Architecture & Neo-Brutalism Design System](#10-ui-architecture--neo-brutalism-design-system)
11. [Local Persistence & Device Capabilities](#11-local-persistence--device-capabilities)
12. [Testing & Verification](#12-testing--verification)
13. [Historical Prototypes (`/unity` & `/pem-mob-godot`)](#13-historical-prototypes-unity--pem-mob-godot)

---

## 1. System Architecture

Koboted separates client presentation, real-time state synchronization, and privileged external API calls into three layers:

1. **Flutter Client (`lib/`):**
   - Renders the Neo-Brutalist UI, handles user navigation (`ShellScreen`), manages state via Riverpod (`authProvider`, `userProfileProvider`) and local `ChangeNotifier` (`RoomSessionManager`), and embeds the interactive 2D office via Flame's `GameWidget<OfficeGame>`.
2. **Firebase BaaS (`firebase_auth`, `cloud_firestore`, `firebase_messaging`):**
   - Provides real-time streams for avatar coordinates, group memberships, rooms/furniture layouts, friend requests, and 1-on-1 chat messages.
   - Authenticates users and issues RS256 JWT ID tokens used to authorize backend requests.
3. **Cloudflare Workers Edge Proxy (`backend/src/index.ts`):**
   - Verifies Firebase ID tokens against Google's JWK endpoint using Web Crypto (`crypto.subtle`).
   - Exchanges a `FIREBASE_SERVICE_ACCOUNT` private key for Google OAuth2 access tokens to call Firestore REST & FCM v1 APIs without exposing service-account credentials on the client.
   - Proxies room-layout generation prompts to Groq (`openai/gpt-oss-120b`) using the server-side `GROQ_API_KEY` secret.

---

## 2. Authentication & Username System

Implemented in [`lib/services/auth_service.dart`](lib/services/auth_service.dart) and [`lib/services/username_service.dart`](lib/services/username_service.dart):

- **Username + Password Sign-Up & Sign-In:**
  - Users register and log in with a `@username` (validated against `^[a-z0-9_]{3,}$`) and a minimum age requirement (`>= 16`).
  - Internally, `AuthService` maps each normalized username to `<username>@koboted.app` and uses Firebase `createUserWithEmailAndPassword` / `signInWithEmailAndPassword`.
  - During registration (`AuthService.register`), a Firestore **transaction** atomically checks `usernames/{username}` for uniqueness, reserves the username (`{ uid }`), and writes `users/{uid}` (including optional pre-picked compressed avatar data URI). If the Firestore write fails or the username is already taken, the newly created Auth account is deleted to prevent orphaned accounts.
- **Google Sign-In:**
  - Uses `google_sign_in` (`GoogleSignIn`) to obtain OAuth tokens and signs in via `FirebaseAuth.instance.signInWithCredential`.
  - First-time Google users get a merged `users/{uid}` document with `username: null` and `authProvider: 'google'`, and can claim a unique username later via `UsernameService.updateUsername`.
- **Reactive Routing:**
  - `authProvider` (`StreamProvider<User?>`) wraps `FirebaseAuth.instance.authStateChanges()`.
  - `App` in `lib/main.dart` watches `authProvider` and `_Root` plays the `OpeningScreen` curtain animation once (persisted via `SharedPreferences` key `'opening_shown'`), then routes to `ShellScreen` or `LoginScreen`.

---

## 3. Firestore Data Model & Collections

| Collection / Path | Key Fields | Purpose |
| :--- | :--- | :--- |
| `users/{uid}` | `uid`, `name`, `username`, `age`, `photoUrl`, `avatarUrl`, `bio`, `email`, `friendIds[]`, `fcmToken`, `fcmTokenUpdatedAt`, `authProvider`, `createdAt`, `updatedAt` | User profile, friend list, compressed avatar data URI / URL, and FCM registration token. |
| `usernames/{username}` | `uid` | Unique username reservation lookup (`allow list: if false` to prevent enumeration). |
| `friend_requests/{senderId}/outgoing/{receiverId}` | `senderId`, `receiverId`, `status` (`pending` / `accepted` / `rejected`), `createdAt` | Outgoing friend requests; queried across senders via `collectionGroup('outgoing')` for incoming requests. |
| `groups/{groupId}` | `name`, `description`, `joinCode`, `ownerId`, `adminIds[]`, `memberIds[]`, `pendingMemberIds[]`, `isPrivate`, `createdAt` | Group metadata, 6-char invite code, RBAC roles, and pending join requests. |
| `groups/{groupId}/rooms/{roomId}` | `id`, `name`, `tileX`, `tileY`, `widthTiles`, `heightTiles`, `colorHex`, `furnitureItems[]` | Custom room coordinates (`tile` units) and placed `FurnitureItem` array. Falls back to `defaultRooms()` when empty. |
| `groups/{groupId}/avatars/{uid}` | `userId`, `username`, `x`, `y`, `roomId`, `isOnline`, `lastUpdated` | Real-time & parked avatar coordinates inside a group's 2D office. |
| `groups/{groupId}/roomPresence/{uid}` | `userId`, `roomId`, `lastSeen` | Active room heartbeat (written every 30s by `RoomPresenceService` while inside a room). |
| `groups/{groupId}/room_pings/{roomId}_{uid}` | `userId`, `roomId`, `lastPingAt` | Server-enforced 10-minute cooldown tracking per user per room. |
| `chat_rooms/{chatRoomId}` | `participants[]`, `lastMessage`, `lastTimestamp` | Deterministic 1-on-1 DM room (`sortedUidA_sortedUidB`). |
| `chat_rooms/{chatRoomId}/messages/{msgId}` | `senderId`, `text`, `timestamp` | Real-time ordered chat messages. |

---

## 4. Security Rules & Indexes

Defined in [`firestore.rules`](firestore.rules) and [`firestore.indexes.json`](firestore.indexes.json):

- **Usernames:** Only `get` is permitted for authenticated users (`list` is blocked). Only the owning `uid` can create, update, or delete.
- **Users & Friends:** Readable by signed-in users. Owners can write their own document. A friend request recipient can atomically add themselves to the sender's `friendIds` inside a transaction (`getAfter` verifies the request transitioned to `accepted`), and a friend can symmetrically remove themselves from the other user's `friendIds`.
- **Groups:** Owners and admins can manage settings, rooms, and members. Non-members can self-add to `memberIds` on public groups (`isPrivate == false`) or `pendingMemberIds` on private groups (`isPrivate == true`). Non-owner members can self-remove to leave.
- **Avatars & Room Presence:** Any authenticated user can read; users may only write/delete their own `uid` document.
- **Rooms:** Only group `ownerId` or members in `adminIds` can write/delete room layouts.
- **Chat Rooms:** Read/update restricted to `request.auth.uid in resource.data.participants`.
- **Indexes:**
  1. Collection group `outgoing` on `(receiverId ASC, status ASC)` for incoming friend requests.
  2. Collection `roomPresence` on `(roomId ASC, lastSeen ASC)` for querying active room occupants within the 5-minute presence window.

---

## 5. 2D Virtual Office Engine (Flame)

Implemented under [`lib/game/`](lib/game/) and hosted by [`OfficeScreen`](lib/screens/office/office_screen.dart):

- **World & Grid (`OfficeMap`):**
  - Map dimensions: `32` columns × `40` rows at `kTileSize = 32.0` px (`1024 × 1280` px world).
  - Supports both the 4 default rooms (`Lounge`, `Game Room`, `Meeting Room`, `Deep Work`) and dynamic Firestore-backed room layouts.
  - **Procedural Doorways & Walls:** `_computeDoorways()` automatically detects adjacent rooms (horizontal or vertical gap `<= 2.5` tiles with overlapping edge `> 2` tiles) and carves 2-tile-wide doorway cutouts. Isolated rooms receive a doorway facing open space toward the map center. `_computeWallTileRects()` constructs 1-tile perimeter walls around every room and subtracts doorways and neighboring room interiors (`_subtractCutouts`) so walls never slice through rooms.
  - **Furniture Rendering:** `FurnitureRenderer` draws 11 procedural furniture types (`sofa`, `coffeeTable`, `desk`, `chair`, `bookshelf`, `plant`, `beanbag`, `gamingStation`, `conferenceTable`, `wallBoard`, `rug`).
- **Local Player (`PlayerComponent`):**
  - Controlled via `JoystickController` (Flame `JoystickComponent` mounted on `camera.viewport`).
  - Moves at `160 px/s` with normalized diagonal vectors and axis-separated X/Y movement (`_tryMove`) for smooth wall sliding against `OfficeMap.walkable()`.
  - Throttles Firestore position syncs to **5 Hz** (`0.2 s` interval) when moved at least `4 px`, plus an immediate final sync on joystick release.
  - Lifecycle observer (`WidgetsBindingObserver` in `OfficeScreen`) marks `isOnline: false` on pause/detach/dispose while preserving coordinates so the avatar remains visible as a parked ghost.
- **Remote & Ghost Avatars (`GhostComponent`):**
  - Smoothly interpolates (`lerp` at `8.0 * dt`) toward incoming Firestore positions.
  - `AvatarState.isCurrentlyOnline` checks `isOnline && age < 2 minutes`. Offline avatars drop to `0.35` alpha and perform a gentle sinusoidal floating animation.

---

## 6. Room Editor & AI Layout Generation

Implemented in [`RoomEditorScreen`](lib/screens/room_editor/room_editor_screen.dart) and [`GroqService`](lib/services/groq_service.dart):

- **Interactive 2D Editor:**
  - Uses Flutter's `InteractiveViewer` (`TransformationController`, scale `0.25x–2.5x`) over a `CustomPaint` tile grid (`_GridTilePainter`).
  - Dual modes: **Free Camera** (`panZoom`) and **Drag & Edit** (`edit`), with tile-snapped dragging and bottom-right corner resizing for rooms, plus drag-and-drop placement for all 11 furniture types and 8 floor color presets.
  - Persists changes atomically via `DatabaseService.saveGroupRooms` using a Firestore `WriteBatch`.
- **AI Layout Generation:**
  - `GroqService.generateRooms(prompt, roomCount: ...)` builds a strict JSON schema & grid-constraint system prompt and sends it with the user's Firebase ID token to `POST /generate-layout` on the Cloudflare Worker.
  - The Worker calls Groq (`openai/gpt-oss-120b`, `response_format: { type: "json_object" }`), and the client validates, clamps room coordinates and furniture bounds within `[1..31] × [1..39]`, and hydrates `Room` / `FurnitureItem` models with UUIDs.

---

## 7. Targeted Room Pings & Push Notifications (FCM)

Implemented in [`FcmService`](lib/services/fcm_service.dart), [`RoomPingService`](lib/services/room_ping_service.dart), [`MainActivity.kt`](android/app/src/main/kotlin/com/example/aplikasi_pokoknya/MainActivity.kt), and [`backend/src/index.ts`](backend/src/index.ts):

1. **Token Lifecycle:** On startup, `FcmService.initialize()` requests notification permission, retrieves the FCM device token, subscribes to `authStateChanges()` and `onTokenRefresh`, and stores `fcmToken` on `users/{uid}`.
2. **Android Channel:** `MainActivity.kt` registers the high-importance `room_ping` `NotificationChannel` on Android 8+ (`API 26+`), matching `default_notification_channel_id` in `AndroidManifest.xml`.
3. **Ping Execution:**
   - Triggered from the slide-down `_RoomBanner` inside `OfficeScreen` or from `RoomDetailScreen`.
   - Client checks local `SharedPreferences` cooldown (`10 minutes`) and sends `POST /ping-room` with `Bearer <firebaseIdToken>`.
   - The Cloudflare Worker verifies membership in `groups/{groupId}`, enforces the server-side `10-minute` cooldown in `groups/{groupId}/room_pings/{roomId}_{uid}`, queries both `avatars` (`roomId == target`) and active `roomPresence` (`roomId == target && lastSeen > now - 5m`), batch-fetches recipient `fcmToken`s from Firestore, and dispatches FCM v1 notifications.

---

## 8. Social Features: Groups, Friends & Chat

- **Groups (`GroupListScreen`, `GroupMenuScreen`, `DatabaseService`):**
  - Public discovery (`watchPublicGroups`) and personal memberships (`watchUserGroups`).
  - 6-character alphanumeric invite codes (`ABCDEFGHJKLMNPQRSTUVWXYZ23456789` excluding ambiguous `0/O/1/I`).
  - Private group join approval queue, member promotion/demotion (`owner` / `admin` / `member`), kick, leave, and group settings editor.
  - `RoomSessionManager` (`ChangeNotifier` singleton) tracks the active room session and in-memory `RoomHistoryItem` log, displayed via `ActiveRoomBanner` and `RoomHistoryScreen`.
- **Friends (`FriendsScreen`):**
  - 3 tabs: **My Friends**, **Requests** (incoming via `collectionGroup('outgoing')`), and **Discover People**.
  - Atomic transactions for sending/accepting/rejecting requests and batched writes for symmetric friend removal (`removeFriend`).
- **Real-Time 1-on-1 Chat (`ChatScreen`, `ChatService`):**
  - Deterministic `chatRoomId` from sorted participant UIDs.
  - Streams `chat_rooms/{chatRoomId}/messages` ordered descending by server timestamp into a reversed `ListView.builder`.

---

## 9. Backend API Reference (Cloudflare Workers)

Source: [`backend/src/index.ts`](backend/src/index.ts) | Config: [`backend/wrangler.toml`](backend/wrangler.toml)

All endpoints accept `POST` (with `OPTIONS` CORS preflight) and require `Authorization: Bearer <Firebase ID Token>`.

### `POST /ping-room`

- **Request Body:** `{ "groupId": string, "roomId": string, "roomName"?: string }`
- **Behavior:**
  1. Verifies caller is in `group.memberIds` (`403` otherwise).
  2. Checks 10-minute cooldown in `groups/{groupId}/room_pings/{roomId}_{uid}`.
  3. Queries `avatars` and `roomPresence` (last 5 minutes) for recipients excluding caller.
  4. Fetches target `fcmToken`s via Firestore `:batchGet`, updates cooldown doc, and sends FCM v1 high-priority messages (`channel_id: "room_ping"`).
- **Response:** `{ "success": boolean, "message": string, "sentCount": number }`

### `POST /generate-layout`

- **Request Body:** `{ "systemPrompt": string, "prompt": string }`
- **Behavior:** Forwards prompt to `https://api.groq.com/openai/v1/chat/completions` (`model: "openai/gpt-oss-120b"`, `temperature: 0.7`, `max_tokens: 8192`, `response_format: { type: "json_object" }`).
- **Response:** `{ "content": string }` (JSON string parsed by `GroqService`).

---

## 10. UI Architecture & Neo-Brutalism Design System

Defined in [`lib/core/theme/app_theme.dart`](lib/core/theme/app_theme.dart) and [`lib/widgets/`](lib/widgets/):

- **Design Tokens:**
  - `NeoColors`: `cream` (`#FFFDF5`), `ink` (`#000000`), `accent` (`#FF6B6B`), `secondary` (`#FFD93D`), `muted` (`#C4B5FD`), `white` (`#FFFFFF`).
  - `NeoShadows`: Hard, unblurred `BoxShadow` offsets (`4×4`, `6×6`, `8×8`, `12×12`).
  - `NeoBorder`: Thick solid black borders (`2 px`, `4 px`, `6 px`) with sharp `BorderRadius.zero` geometry.
  - `NeoTextStyles`: `SpaceGrotesk` font family across weights `400`–`900`.
- **Custom Widgets & Visuals:**
  - `NeoPressable`: Builder-based pressable wrapper tracking tap state to offset shadows/translations.
  - `GridBackground`: `CustomPainter` rendering a subtle graph-paper coordinate grid.
  - `ParticleText`: `Ticker`-driven `CustomPaint` effect that rasterizes text offscreen (`ui.PictureRecorder`), samples glyph pixels, scatters up to 5,200 particles, and converges them with pointer repulsion and idle drift.
  - `GradientWaves`: Pure Canvas multi-layer sine-wave animation with pointer parallax (plus `shaders/gradient_waves.frag` GLSL shader asset).
  - `UserAvatar` & `CleanAvatar`: Render Base64 `data:image/...` URIs, network URLs, or monogram fallback initials.
  - `ActiveRoomBanner`: `ListenableBuilder` subscribed to `RoomSessionManager` for quick room rejoin.

---

## 11. Local Persistence & Device Capabilities

- **`shared_preferences`:**
  - `'opening_shown'`: Ensures the `OpeningScreen` splash curtain plays once.
  - `'ping_cooldown_<groupId>_<roomId>'`: Local epoch millisecond timestamp for instant cooldown countdown UI.
  - `'pref_push_notifications'`, `'pref_email_notifications'`, `'pref_private_account'`, `'pref_allow_direct_messages'`: Local toggles on `ProfileScreen`.
- **Image Picking & Compression:**
  - `AvatarService` (`image_picker` + `flutter_image_compress`) selects gallery images, resizes/compresses them to `320×320` JPEG at quality `75`, and encodes them as `data:image/jpeg;base64,...` strings stored directly in Firestore without requiring Firebase Storage.

---

## 12. Testing & Verification

- **Widget & Auth Tests ([`test/widget_test.dart`](test/widget_test.dart)):**
  - `App smoke test` (overrides `authProvider` with `Stream.value(null)` and verifies `OpeningScreen` transitions to `LoginScreen`).
  - `Firebase startup errors` fallback UI check.
  - Age gate validation (`AuthService.register` rejects `age < 16` with `AuthException`).
- **Game Map Tests ([`test/game/office_map_test.dart`](test/game/office_map_test.dart)):**
  - Verifies all 4 default room doorways are walkable, exterior/wall tiles are blocked, and custom non-uniform/isolated rooms remain reachable without wall slicing.

---

## 13. Historical Prototypes (`/unity` & `/pem-mob-godot`)

Early architecture explorations evaluated **Unity** (`flutter_unity_widget` + Unity Relay/Photon Fusion, documented in [`unity/README.md`](unity/README.md)) and **Godot** (`pem-mob-godot/`). Those integrations were superseded by the pure-Flutter **Flame** 2D engine (`lib/game/`) to eliminate heavy native bridge dependencies, avoid Gradle/AGP compatibility issues with `flutter_unity_widget`, and keep the virtual office lightweight and cross-platform.
