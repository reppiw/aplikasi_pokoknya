export interface Env {
  FIREBASE_PROJECT_ID: string;
  GROQ_API_KEY: string;
  FIREBASE_SERVICE_ACCOUNT: string;
}

interface ServiceAccount {
  client_email: string;
  private_key: string;
  project_id?: string;
}

interface JwkKey {
  kid: string;
  kty: string;
  alg: string;
  n: string;
  e: string;
}

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
};

const COOLDOWN_MS = 10 * 60 * 1000;
const PRESENCE_WINDOW_MS = 5 * 60 * 1000;
const GROQ_ENDPOINT = 'https://api.groq.com/openai/v1/chat/completions';
const GROQ_MODEL = 'openai/gpt-oss-120b';

let cachedJwks: { keys: JwkKey[]; fetchedAt: number } | null = null;
let cachedGoogleToken: { token: string; expiresAt: number } | null = null;

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (request.method !== 'POST') {
      return jsonResponse({ error: 'Method not allowed' }, 405);
    }

    const url = new URL(request.url);
    let uid: string;
    try {
      uid = await verifyFirebaseIdToken(request, env.FIREBASE_PROJECT_ID);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Unauthorized';
      return jsonResponse({ error: msg }, 401);
    }

    try {
      if (url.pathname === '/ping-room') {
        return await handlePingRoom(request, env, uid);
      }
      if (url.pathname === '/generate-layout') {
        return await handleGenerateLayout(request, env);
      }
      return jsonResponse({ error: 'Not found' }, 404);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Internal server error';
      return jsonResponse({ error: msg }, 500);
    }
  },
};

function jsonResponse(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json', ...CORS_HEADERS },
  });
}

// ── Firebase ID Token Verification ────────────────────────────────────────────

async function verifyFirebaseIdToken(request: Request, projectId: string): Promise<string> {
  const authHeader = request.headers.get('Authorization') ?? '';
  if (!authHeader.startsWith('Bearer ')) {
    throw new Error('Missing Bearer token');
  }
  const token = authHeader.slice(7).trim();
  const parts = token.split('.');
  if (parts.length !== 3) {
    throw new Error('Malformed JWT');
  }

  const header = JSON.parse(decodeBase64UrlString(parts[0])) as { kid?: string; alg?: string };
  const payload = JSON.parse(decodeBase64UrlString(parts[1])) as {
    aud?: string;
    iss?: string;
    sub?: string;
    exp?: number;
  };

  if (header.alg !== 'RS256' || !header.kid) {
    throw new Error('Unsupported JWT algorithm');
  }

  const nowSec = Math.floor(Date.now() / 1000);
  if (!payload.exp || payload.exp <= nowSec) {
    throw new Error('Token expired');
  }
  if (payload.aud !== projectId) {
    throw new Error('Invalid token audience');
  }
  if (payload.iss !== `https://securetoken.google.com/${projectId}`) {
    throw new Error('Invalid token issuer');
  }
  if (!payload.sub) {
    throw new Error('Token missing subject');
  }

  const jwk = await getGoogleJwk(header.kid);
  const cryptoKey = await crypto.subtle.importKey(
    'jwk',
    jwk,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  );

  const signingInput = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  const signature = decodeBase64UrlBytes(parts[2]);
  const valid = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', cryptoKey, signature, signingInput);

  if (!valid) {
    throw new Error('Invalid token signature');
  }

  return payload.sub;
}

async function getGoogleJwk(kid: string): Promise<JwkKey> {
  const now = Date.now();
  if (!cachedJwks || now - cachedJwks.fetchedAt > 60 * 60 * 1000) {
    const res = await fetch(
      'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com',
    );
    if (!res.ok) {
      throw new Error('Failed to fetch Firebase public keys');
    }
    const data = (await res.json()) as { keys: JwkKey[] };
    cachedJwks = { keys: data.keys, fetchedAt: now };
  }
  const key = cachedJwks.keys.find((k) => k.kid === kid);
  if (!key) {
    throw new Error('Matching public key not found');
  }
  return key;
}

// ── Google Service Account OAuth2 Token ───────────────────────────────────────

async function getGoogleAccessToken(env: Env): Promise<string> {
  const now = Date.now();
  if (cachedGoogleToken && cachedGoogleToken.expiresAt > now + 5 * 60 * 1000) {
    return cachedGoogleToken.token;
  }

  if (!env.FIREBASE_SERVICE_ACCOUNT) {
    throw new Error('FIREBASE_SERVICE_ACCOUNT secret is not configured');
  }

  const sa = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT) as ServiceAccount;
  const iat = Math.floor(now / 1000);
  const exp = iat + 3600;

  const headerB64 = encodeBase64UrlString(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claimB64 = encodeBase64UrlString(
    JSON.stringify({
      iss: sa.client_email,
      scope:
        'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat,
      exp,
    }),
  );

  const signingInput = `${headerB64}.${claimB64}`;
  const privateKey = await importPkcs8PrivateKey(sa.private_key);
  const sigBuffer = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    privateKey,
    new TextEncoder().encode(signingInput),
  );
  const jwt = `${signingInput}.${encodeBase64UrlBytes(new Uint8Array(sigBuffer))}`;

  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: jwt,
    }),
  });

  if (!tokenRes.ok) {
    const errBody = await tokenRes.text();
    throw new Error(`OAuth2 token exchange failed: ${errBody}`);
  }

  const tokenJson = (await tokenRes.json()) as { access_token: string; expires_in: number };
  cachedGoogleToken = {
    token: tokenJson.access_token,
    expiresAt: now + tokenJson.expires_in * 1000,
  };
  return cachedGoogleToken.token;
}

async function importPkcs8PrivateKey(pem: string): Promise<CryptoKey> {
  const cleaned = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  const binary = atob(cleaned);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return crypto.subtle.importKey(
    'pkcs8',
    bytes,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
}

// ── Route: /ping-room ─────────────────────────────────────────────────────────

async function handlePingRoom(request: Request, env: Env, uid: string): Promise<Response> {
  const body = (await request.json()) as {
    groupId?: string;
    roomId?: string;
    roomName?: string;
  };
  const groupId = body.groupId?.trim() ?? '';
  const roomId = body.roomId?.trim() ?? '';
  const roomName = body.roomName?.trim() || roomId;

  if (!groupId || !roomId) {
    return jsonResponse({ success: false, message: 'groupId and roomId are required.' }, 400);
  }

  const accessToken = await getGoogleAccessToken(env);
  const projectId = env.FIREBASE_PROJECT_ID;
  const fsBase = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;

  // 1. Verify caller is a member of the group
  const groupDoc = await firestoreGet(`${fsBase}/groups/${encodeURIComponent(groupId)}`, accessToken);
  if (!groupDoc) {
    return jsonResponse({ success: false, message: 'Group not found.' }, 404);
  }
  const memberIds = extractStringArray(groupDoc.fields?.memberIds);
  if (!memberIds.includes(uid)) {
    return jsonResponse({ success: false, message: 'You are not a member of this group.' }, 403);
  }

  // 2. Check server-side cooldown
  const cooldownDocPath = `${fsBase}/groups/${encodeURIComponent(groupId)}/room_pings/${encodeURIComponent(`${roomId}_${uid}`)}`;
  const cooldownDoc = await firestoreGet(cooldownDocPath, accessToken);
  const lastPingIso = cooldownDoc?.fields?.lastPingAt?.timestampValue;
  if (lastPingIso) {
    const elapsed = Date.now() - Date.parse(lastPingIso);
    if (elapsed < COOLDOWN_MS) {
      const remSec = Math.ceil((COOLDOWN_MS - elapsed) / 1000);
      const m = Math.floor(remSec / 60);
      const s = remSec % 60;
      return jsonResponse({
        success: false,
        message: `Cooldown: ${m}m ${s}s remaining.`,
      });
    }
  }

  // 3. Get sender's display name
  const senderDoc = await firestoreGet(`${fsBase}/users/${encodeURIComponent(uid)}`, accessToken);
  const username = senderDoc?.fields?.username?.stringValue ?? '';
  const name = senderDoc?.fields?.name?.stringValue ?? '';
  const senderName = username ? `@${username}` : name || 'Someone';

  // 4. Query all avatars (live + parked ghosts) AND active roomPresence in this room
  const cutoffIso = new Date(Date.now() - PRESENCE_WINDOW_MS).toISOString();
  const [avatarsRes, presenceRes] = await Promise.all([
    fetch(`${fsBase}/groups/${encodeURIComponent(groupId)}:runQuery`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        structuredQuery: {
          from: [{ collectionId: 'avatars' }],
          where: {
            fieldFilter: {
              field: { fieldPath: 'roomId' },
              op: 'EQUAL',
              value: { stringValue: roomId },
            },
          },
        },
      }),
    }),
    fetch(`${fsBase}/groups/${encodeURIComponent(groupId)}:runQuery`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        structuredQuery: {
          from: [{ collectionId: 'roomPresence' }],
          where: {
            compositeFilter: {
              op: 'AND',
              filters: [
                {
                  fieldFilter: {
                    field: { fieldPath: 'roomId' },
                    op: 'EQUAL',
                    value: { stringValue: roomId },
                  },
                },
                {
                  fieldFilter: {
                    field: { fieldPath: 'lastSeen' },
                    op: 'GREATER_THAN',
                    value: { timestampValue: cutoffIso },
                  },
                },
              ],
            },
          },
        },
      }),
    }),
  ]);

  if (!avatarsRes.ok) {
    const errText = await avatarsRes.text();
    throw new Error(`Avatars query failed: ${errText}`);
  }

  const avatarRows = (await avatarsRes.json()) as Array<{ document?: { name: string } }>;
  const targetIdSet = new Set<string>();
  for (const row of avatarRows) {
    const id = row.document?.name.split('/').pop() ?? '';
    if (id && id !== uid) targetIdSet.add(id);
  }

  if (presenceRes.ok) {
    const presenceRows = (await presenceRes.json()) as Array<{ document?: { name: string } }>;
    for (const row of presenceRows) {
      const id = row.document?.name.split('/').pop() ?? '';
      if (id && id !== uid) targetIdSet.add(id);
    }
  }

  const targetIds = Array.from(targetIdSet);

  if (targetIds.length === 0) {
    return jsonResponse({
      success: false,
      message: 'No one else is in this room right now.',
      sentCount: 0,
    });
  }

  // 5. Fetch FCM tokens for target users via batchGet
  const batchRes = await fetch(`${fsBase}:batchGet`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      documents: targetIds.map(
        (id) => `projects/${projectId}/databases/(default)/documents/users/${id}`,
      ),
    }),
  });

  if (!batchRes.ok) {
    const errText = await batchRes.text();
    throw new Error(`Failed to fetch user tokens: ${errText}`);
  }

  const batchRows = (await batchRes.json()) as Array<{
    found?: { fields?: { fcmToken?: { stringValue?: string } } };
  }>;
  const tokens = batchRows
    .map((row) => row.found?.fields?.fcmToken?.stringValue ?? '')
    .filter((t) => t.length > 0);

  // Record cooldown regardless of reachable devices to prevent spam
  await fetch(cooldownDocPath, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      fields: {
        userId: { stringValue: uid },
        roomId: { stringValue: roomId },
        lastPingAt: { timestampValue: new Date().toISOString() },
      },
    }),
  });

  // 6. Persist in-app notifications in Firestore for all targeted users
  const title = `Koboted — ${roomName}`;
  const msgBody = `${senderName} is calling everyone to ${roomName}!`;
  const createdAtIso = new Date().toISOString();

  await Promise.all(
    targetIds.map((targetId) =>
      fetch(`${fsBase}/users/${encodeURIComponent(targetId)}/notifications`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          fields: {
            type: { stringValue: 'room_ping' },
            title: { stringValue: title },
            body: { stringValue: msgBody },
            groupId: { stringValue: groupId },
            roomId: { stringValue: roomId },
            roomName: { stringValue: roomName },
            senderId: { stringValue: uid },
            senderName: { stringValue: senderName },
            read: { booleanValue: false },
            createdAt: { timestampValue: createdAtIso },
          },
        }),
      }).catch(() => undefined),
    ),
  );

  if (tokens.length === 0) {
    return jsonResponse({
      success: false,
      message: 'No reachable devices found — users may not have notifications enabled.',
      sentCount: 0,
    });
  }

  // 7. Send FCM v1 messages
  let successCount = 0;

  await Promise.all(
    tokens.map(async (token) => {
      const fcmRes = await fetch(
        `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${accessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            message: {
              token,
              notification: { title, body: msgBody },
              android: {
                priority: 'HIGH',
                notification: {
                  channel_id: 'room_ping',
                  click_action: 'FLUTTER_NOTIFICATION_CLICK',
                },
              },
              data: {
                type: 'room_ping',
                groupId,
                roomId,
                roomName,
                senderId: uid,
                senderName,
              },
            },
          }),
        },
      );
      if (fcmRes.ok) {
        successCount++;
      }
    }),
  );

  if (successCount > 0) {
    return jsonResponse({
      success: true,
      message: `Pinged ${successCount} ${successCount === 1 ? 'person' : 'people'} in $roomName!`.replace(
        '$roomName',
        roomName,
      ),
      sentCount: successCount,
    });
  }

  return jsonResponse({
    success: false,
    message: 'Failed to deliver ping notifications.',
    sentCount: 0,
  });
}

// ── Route: /generate-layout ───────────────────────────────────────────────────

async function handleGenerateLayout(request: Request, env: Env): Promise<Response> {
  if (!env.GROQ_API_KEY) {
    return jsonResponse({ error: 'GROQ_API_KEY secret is not configured' }, 500);
  }

  const body = (await request.json()) as {
    systemPrompt?: string;
    prompt?: string;
  };
  const prompt = body.prompt?.trim() ?? '';
  const systemPrompt = body.systemPrompt?.trim() ?? '';

  if (!prompt || !systemPrompt) {
    return jsonResponse({ error: 'prompt and systemPrompt are required' }, 400);
  }

  const groqRes = await fetch(GROQ_ENDPOINT, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${env.GROQ_API_KEY}`,
    },
    body: JSON.stringify({
      model: GROQ_MODEL,
      messages: [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: prompt },
      ],
      temperature: 0.7,
      max_tokens: 8192,
      response_format: { type: 'json_object' },
    }),
  });

  const groqText = await groqRes.text();
  if (!groqRes.ok) {
    return jsonResponse({ error: `Groq API error ${groqRes.status}: ${groqText}` }, groqRes.status);
  }

  const groqJson = JSON.parse(groqText) as {
    choices?: Array<{ message?: { content?: string } }>;
  };
  const content = groqJson.choices?.[0]?.message?.content ?? '';
  return jsonResponse({ content });
}

// ── Firestore REST & Base64 Helpers ───────────────────────────────────────────

interface FirestoreDoc {
  fields?: Record<string, {
    stringValue?: string;
    timestampValue?: string;
    arrayValue?: { values?: Array<{ stringValue?: string }> };
  }>;
}

async function firestoreGet(url: string, accessToken: string): Promise<FirestoreDoc | null> {
  const res = await fetch(url, {
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (res.status === 404) return null;
  if (!res.ok) {
    throw new Error(`Firestore GET failed (${res.status}): ${await res.text()}`);
  }
  return (await res.json()) as FirestoreDoc;
}

function extractStringArray(field?: {
  arrayValue?: { values?: Array<{ stringValue?: string }> };
}): string[] {
  return (field?.arrayValue?.values ?? [])
    .map((v) => v.stringValue ?? '')
    .filter((s) => s.length > 0);
}

function decodeBase64UrlString(b64url: string): string {
  return new TextDecoder().decode(decodeBase64UrlBytes(b64url));
}

function decodeBase64UrlBytes(b64url: string): Uint8Array {
  const padded = b64url.replace(/-/g, '+').replace(/_/g, '/').padEnd(
    b64url.length + ((4 - (b64url.length % 4)) % 4),
    '=',
  );
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function encodeBase64UrlString(str: string): string {
  return encodeBase64UrlBytes(new TextEncoder().encode(str));
}

function encodeBase64UrlBytes(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
