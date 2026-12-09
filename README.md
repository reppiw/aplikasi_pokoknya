# Koboted (`aplikasi_pokoknya`)

**Koboted** is a Neo-Brutalist **Spatial Social Hub** built with **Flutter**, the **Flame 2D game engine**, **Firebase**, and a **Cloudflare Workers** backend. Instead of relying solely on traditional text status messages, friends and teams express their availability and mood by moving their avatars through a shared, customizable 2D virtual office—complete with persistent ghost avatars for offline members, targeted room ping push notifications, AI-assisted office layout generation, group discovery, friend management, and 1-on-1 real-time chat.

> Repository: [github.com/reppiw/aplikasi_pokoknya](https://github.com/reppiw/aplikasi_pokoknya)

---

## Key Features

- **2D Virtual Office (Flame Engine):** Walk around a tile-based (`32×40` tiles, `32 px` per tile) virtual office using a HUD virtual joystick with AABB wall collision, automatic doorway carving, and smooth camera following.
- **Live & Parked Ghost Avatars:** Your avatar position and active room sync in real time to Cloud Firestore. Online peers glide smoothly via client-side interpolation (`lerp`), while offline members remain "parked" as gently floating translucent ghost avatars at their last known coordinates.
- **Visual Room & Map Editor + AI Layout Generator:** Group owners and admins can add/delete/drag/resize rooms, customize floor colors, place 11 types of furniture on an interactive pan-and-zoom canvas, or generate entire layouts from natural-language prompts via a Groq-backed AI endpoint (`POST /generate-layout`).
- **Targeted Room Pings (FCM v1):** Send high-priority push notifications (`room_ping` Android channel) to everyone currently inside—or parked in—a specific room, protected by a 10-minute per-user, per-room cooldown (enforced both locally and on the server).
- **Groups, Roles & Discovery:** Create public or private groups with 6-character join codes, browse public groups, manage join requests, promote/demote admins, and view active room sessions or room visit history.
- **Friends & Real-Time Direct Messaging:** Search and add friends by `@username` or user discovery, accept/reject incoming requests via Firestore transactions, and chat 1-on-1 in real time.
- **Dual Authentication & Profile Customization:** Sign in with `@username` + password (mapped internally to `@koboted.app` via Firebase Auth) or **Google Sign-In**, with compressed Base64 data-URI avatar uploads and local preference persistence.
- **Neo-Brutalism UI System:** Bold ink borders, hard offset shadows, `SpaceGrotesk` typography, custom `CustomPaint` particle-text hero animation (`ParticleText`), graph-paper `GridBackground`, and tactile `NeoPressable` interactions.

---

## Tech Stack Overview

| Layer | Technology |
| :--- | :--- |
| **Client Framework** | Flutter (Dart SDK `^3.13.2`, Material 3) |
| **State Management** | `flutter_riverpod` (`^3.4.3`), `ChangeNotifier` (`RoomSessionManager`), `ValueNotifier` |
| **2D Game Engine** | `flame` (`^1.38.2`), `flame_tiled` (`^3.1.2`) |
| **Authentication** | `firebase_auth` (`^6.7.0`), `google_sign_in` (`^6.2.1`) |
| **Database & Sync** | `cloud_firestore` (`^6.10.2`) |
| **Push Notifications** | `firebase_messaging` (`^16.7.0`), Android `NotificationChannel` (`room_ping`), FCM HTTP v1 API |
| **Backend Proxy** | Cloudflare Workers (TypeScript, Web Crypto API, Wrangler CLI) |
| **AI Layout Generation** | Groq Chat Completions API (`openai/gpt-oss-120b`, JSON mode) via Worker `/generate-layout` |
| **Media & Storage** | `image_picker`, `flutter_image_compress`, `shared_preferences` |
| **Utilities** | `http`, `uuid`, custom GLSL/Canvas visual effects |

---

## Architecture at a Glance

```text
┌──────────────────────────────────────────────────────────────────────┐
│                         Flutter Client (Koboted)                     │
│                                                                      │
│  Riverpod (authProvider, userProfileProvider)                        │
│  Screens (Opening, Login/Register, Shell, Home, Friends, Chat,       │
│           Groups, OfficeScreen + Flame OfficeGame, RoomEditor,       │
│           Profile)                                                   │
└───────────┬───────────────────────────────┬──────────────────────────┘
            │ Firebase SDK                  │ HTTPS + Firebase ID Token
            ▼                               ▼
┌───────────────────────────┐   ┌──────────────────────────────────────┐
│      Firebase Platform    │   │   Cloudflare Worker (backend/)       │
│                           │   │                                      │
│  • Firebase Auth          │   │  • Verifies RS256 Firebase JWT       │
│  • Cloud Firestore        │   │  • POST /ping-room                   │
│    - users/{uid}          │   │    (cooldown + Firestore + FCM v1)   │
│    - usernames/{name}     │   │  • POST /generate-layout             │
│    - groups/{gid}/...     │   │    (proxies prompt to Groq API)      │
│    - chat_rooms/{cid}/... │   └───────────────┬──────────────────────┘
│    - friend_requests/...  │                   │
│  • Firebase Cloud         │◄──────────────────┴──► Groq API
│    Messaging (FCM)        │     FCM v1 / Firestore REST
└───────────────────────────┘
```

For a deep dive into every subsystem, data model, Firestore schema, security rule, and widget pattern, see **[DOCUMENTATION.md](DOCUMENTATION.md)**.

---

## Project Structure

```text
aplikasi_pokoknya/
├── android/                   # Android native host (MainActivity creates 'room_ping' channel)
├── assets/                    # Background images, character sprites, fonts (SpaceGrotesk)
├── backend/                   # Cloudflare Workers TypeScript proxy (/ping-room, /generate-layout)
│   ├── src/index.ts           # Worker entrypoint, JWT verifier, OAuth2 signer, route handlers
│   ├── wrangler.toml          # Cloudflare Workers configuration
│   └── README.md              # Backend deployment guide
├── lib/
│   ├── main.dart              # App bootstrap, Firebase/FCM init, ProviderScope, _Root router
│   ├── firebase_options.dart  # FlutterFire configuration (Android & Web)
│   ├── core/                  # AppConstants, Neo-Brutalism AppTheme, logger, string_utils
│   ├── game/                  # Flame OfficeGame & components (OfficeMap, Player, Ghost, Joystick)
│   ├── models/                # AppUser, Group, Room, FurnitureItem, AvatarState, RoomHistoryItem
│   ├── providers/             # Riverpod StreamProviders (authProvider, userProfileProvider)
│   ├── screens/               # Auth, Home, Friends, Chat, Groups, Office, RoomEditor, Profile
│   ├── services/              # Auth, Database, FCM, Groq, RoomPing, RoomPresence, Session, etc.
│   └── widgets/               # ActiveRoomBanner, CleanAvatar, UserAvatar, GridBackground,
│                              # NeoPressable, ParticleText, GradientWaves
├── shaders/                   # GLSL fragment shader (gradient_waves.frag)
├── test/                      # Widget & Flame map unit tests
├── firestore.rules            # Firestore security rules
├── firestore.indexes.json     # Composite & collection-group Firestore indexes
├── DOCUMENTATION.md           # Full technical & architecture documentation
└── pubspec.yaml               # Flutter dependencies & assets
```

*(Note: `/unity` and `/pem-mob-godot` contain earlier 3D/engine exploration docs and prototypes; the production virtual office runs on Flame inside Flutter.)*

---

## Getting Started

### 1. Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart `^3.13.2`)
- [Firebase CLI](https://firebase.google.com/docs/cli) (for deploying Firestore rules and indexes)
- [Node.js](https://nodejs.org/) + npm (for deploying the Cloudflare Workers backend)

### 2. Clone & Install Dependencies

```sh
git clone https://github.com/reppiw/aplikasi_pokoknya.git
cd aplikasi_pokoknya
flutter pub get
```

### 3. Firebase Configuration

The project includes `lib/firebase_options.dart` configured for Android and Web (`koboted-app`). If you are setting up your own Firebase project:

1. Run `flutterfire configure` or place your `google-services.json` in `android/app/` (gitignored).
2. In Firebase Console → **Authentication → Sign-in method**, enable:
   - **Email/Password** (used internally for username sign-in via `<username>@koboted.app`)
   - **Google** (configure Web Client ID in `lib/services/auth_service.dart` if using a new project)
3. Create a **Cloud Firestore** database and deploy the rules and indexes from the repo root:

```sh
firebase deploy --only firestore:rules,firestore:indexes
```

### 4. Backend Setup (Cloudflare Workers)

Room pings and AI layout generation require the Cloudflare Worker in `backend/` so no API keys or Google service account private keys are shipped in the client app. See [`backend/README.md`](backend/README.md) for full details.

```sh
cd backend
npm install
npx wrangler login
npx wrangler secret put GROQ_API_KEY
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT
npx wrangler deploy
```

### 5. Run the App

Pass your deployed Worker URL via `--dart-define`:

```sh
flutter run --dart-define=BACKEND_URL=https://koboted-backend.<your-subdomain>.workers.dev
```

For release builds (e.g., Android APK):

```sh
flutter build apk --dart-define=BACKEND_URL=https://koboted-backend.<your-subdomain>.workers.dev
```

*(You can also store `BACKEND_URL` in `.env.json` locally and pass `--dart-define-from-file=.env.json`; `.env.json` is gitignored.)*

---

## Testing & Quality Checks

Run the Flutter test suite and static analyzer:

```sh
flutter test
flutter analyze
```

Type-check the Cloudflare Worker backend:

```sh
cd backend
npm run typecheck
```
