import type { Config } from '@netlify/functions';
import { readSupabaseConfig } from '../../src/data/config';
import { SupabaseStore } from '../lib/supabaseStore';

/**
 * Runs once a day so the free Supabase project never sits idle long enough
 * to be paused between tournament nights.
 *
 * Old layout: a tiny database read with the server key. Shared site (VITE_RACSY_SHARED=1):
 * calls the Supabase function's setup check, which reads the database too and needs no secret.
 */
export default async () => {
  try {
    if ((process.env.VITE_RACSY_SHARED ?? '').trim() === '1') {
      const { config } = readSupabaseConfig(process.env.VITE_SUPABASE_URL, process.env.VITE_SUPABASE_ANON_KEY);
      if (!config) throw new Error('VITE_SUPABASE_URL is missing');
      const res = await fetch(`${config.url}/functions/v1/racsy/health`);
      if (!res.ok) console.error('keep-alive setup check failed:', res.status, await res.text());
    } else {
      const { db } = SupabaseStore.fromEnv();
      const { error } = await db.from('tournaments').select('id', { head: true, count: 'exact' });
      if (error) console.error('keep-alive query failed:', error.message);
    }
  } catch (e) {
    console.error('keep-alive skipped:', (e as Error).message);
  }
  return new Response('ok');
};

export const config: Config = { schedule: '@daily' };
