import { beforeAll, describe, expect, it, vi } from 'vitest';

type Cb = (status: string) => void;

/** A stand-in Realtime client: removeChannel reports CLOSED like the real one. */
function fakeDb() {
  const channels: { topic: string; cb?: Cb }[] = [];
  return {
    channels,
    channel(topic: string) {
      const ch = {
        topic,
        cb: undefined as Cb | undefined,
        on() {
          return ch;
        },
        subscribe(cb: Cb) {
          ch.cb = cb;
          return ch;
        },
      };
      channels.push(ch);
      return ch;
    },
    async removeChannel(ch: { cb?: Cb }) {
      ch.cb?.('CLOSED');
      return 'ok';
    },
  };
}

beforeAll(() => {
  vi.stubGlobal('window', { addEventListener() {}, removeEventListener() {} });
  vi.stubGlobal('document', { addEventListener() {}, removeEventListener() {}, visibilityState: 'visible' });
  vi.stubGlobal('navigator', { onLine: true });
});

async function makeBackend(venue: boolean) {
  const { SupabaseBackend } = await import('./supabaseBackend');
  const b = new SupabaseBackend('https://example.supabase.co', 'sb_publishable_x', venue ? { venue: { id: 'v1', slug: 'bar' } } : {});
  const db = fakeDb();
  (b as unknown as { db: unknown }).db = db;
  const seen: string[] = [];
  b.onStatus((s) => seen.push(s));
  return { b, db, seen };
}

describe('live connection status', () => {
  it('shared layout: leaving every live screen does not show Reconnecting', async () => {
    const { b, db, seen } = await makeBackend(true);
    const stop = b.subscribe('*', () => {});
    db.channels[0].cb?.('SUBSCRIBED');
    stop();
    await Promise.resolve();
    expect(seen).not.toContain('reconnecting');
  });

  it('shared layout: a real drop still shows Reconnecting', async () => {
    const { b, db, seen } = await makeBackend(true);
    b.subscribe('*', () => {});
    db.channels[0].cb?.('SUBSCRIBED');
    db.channels[0].cb?.('CHANNEL_ERROR');
    expect(seen).toContain('reconnecting');
  });

  it('old layout: closing a screen does not show Reconnecting', async () => {
    const { b, db, seen } = await makeBackend(false);
    const stop = b.subscribe('*', () => {});
    db.channels[0].cb?.('SUBSCRIBED');
    stop();
    await Promise.resolve();
    expect(seen).not.toContain('reconnecting');
  });
});
