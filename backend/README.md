# Koboted Backend (Cloudflare Workers Free Tier)

Handles privileged operations so no secrets are bundled in the Flutter app:
- `POST /ping-room` — Verifies Firebase ID token, enforces a 10-minute server-side cooldown, queries active room presence, and sends FCM v1 push notifications.
- `POST /generate-layout` — Verifies Firebase ID token and proxies AI room generation to Groq.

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

3. Deploy:
   ```sh
   npx wrangler deploy
   ```

4. Build/run Flutter with your deployed Worker URL:
   ```sh
   flutter run --dart-define=BACKEND_URL=https://koboted-backend.<your-subdomain>.workers.dev
   ```
