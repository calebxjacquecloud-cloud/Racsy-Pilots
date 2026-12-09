/**
 * Host sessions for the shared server. A token names one bar and that bar's PIN version,
 * lasts one night, and is signed with a key only the server knows. Changing a bar's PIN
 * (racsy.set_host_pin) bumps its version and signs that bar's iPads out; other bars stay in.
 */
export const SESSION_HOURS = 12;

export interface HostClaims {
  v: string; // venue id
  pv: number; // pin version when signed in
  exp: number; // ms since epoch
}

const enc = new TextEncoder();

function b64url(bytes: Uint8Array): string {
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function fromB64url(s: string): Uint8Array<ArrayBuffer> {
  const pad = s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4);
  const bin = atob(pad);
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

const keys = new Map<string, Promise<CryptoKey>>();
function signingKey(secret: string): Promise<CryptoKey> {
  if (!secret) throw new Error('The server secret is missing');
  const hit = keys.get(secret);
  if (hit) return hit;
  const key = crypto.subtle
    .digest('SHA-256', enc.encode(`racsy-host-token:${secret}`))
    .then((raw) => crypto.subtle.importKey('raw', raw, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']));
  keys.set(secret, key);
  return key;
}

export async function issueToken(secret: string, venueId: string, pinVersion: number, now = Date.now()) {
  const expiresAt = now + SESSION_HOURS * 3600_000;
  const claims: HostClaims = { v: venueId, pv: pinVersion, exp: expiresAt };
  const payload = b64url(enc.encode(JSON.stringify(claims)));
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', await signingKey(secret), enc.encode(payload)));
  return { token: `${payload}.${b64url(sig)}`, expiresAt };
}

/** The token's claims if the signature is right and it hasn't expired, else null. */
export async function readToken(secret: string, token: string | null, now = Date.now()): Promise<HostClaims | null> {
  if (!token) return null;
  const [payload, sig] = token.split('.');
  if (!payload || !sig) return null;
  try {
    const ok = await crypto.subtle.verify('HMAC', await signingKey(secret), fromB64url(sig), enc.encode(payload));
    if (!ok) return null;
    const c = JSON.parse(new TextDecoder().decode(fromB64url(payload))) as HostClaims;
    if (typeof c.v !== 'string' || typeof c.pv !== 'number' || typeof c.exp !== 'number' || c.exp <= now) return null;
    return c;
  } catch {
    return null;
  }
}

export function bearer(req: Request): string | null {
  const h = req.headers.get('authorization') ?? '';
  return h.startsWith('Bearer ') ? h.slice(7) : null;
}
