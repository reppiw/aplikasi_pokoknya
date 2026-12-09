# Koboted Backend (Cloudflare Workers Free Tier)

Handles privileged operations so no secrets are bundled in the Flutter app:
- `POST /ping-room` — Verifies Firebase ID token, checks group membership, enforces a 10-minute server-side cooldown (`groups/{groupId}/room_pings/{roomId}_{uid}`), queries both `avatars` (live + parked ghosts) and active `roomPresence` (last 5 minutes), and sends FCM v1 push notifications (`room_ping` channel).
- `POST /generate-layout` — Verifies Firebase ID token and proxies AI room generation to Groq (`openai/gpt-oss-120b`, JSON object response).

## Deploy (Free Tier, No Credit Card Required)

1. Install dependencies:
   ```sh
   cd backend
   npm install
   ```

2. Log in to Cloudflare and upload your secrets:
   ```sh
   npx wrangler login
   npx wrangler secret put GROQ_API_KEY
   npx wrangler secret put FIREBASE_SERVICE_ACCOUNT
   ```
   *(For `FIREBASE_SERVICE_ACCOUNT`, paste the contents of a newly rotated Firebase service account JSON from Google Cloud Console, and delete/revoke the old key that was previously in `assets/service_account.json`.)*

3. Type-check and deploy:
   ```sh
   npm run typecheck
   npx wrangler deploy
   ```

4. Build/run Flutter with your deployed Worker URL:
   ```sh
   flutter run --dart-define=BACKEND_URL=https://koboted-backend.<your-subdomain>.workers.dev
   ```
