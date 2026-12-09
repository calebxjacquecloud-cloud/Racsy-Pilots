import { applyBranding, SHARED, VENUE_SLUG } from '../brand';
import type { Backend } from './backend';
import { readSupabaseConfig, supabaseSchema } from './config';
import { DemoBackend } from './demoBackend';
import { SupabaseBackend, type SharedVenue } from './supabaseBackend';

const { config, problem } = readSupabaseConfig(import.meta.env.VITE_SUPABASE_URL, import.meta.env.VITE_SUPABASE_ANON_KEY);

/** A setup mistake to show on screen instead of running the app. */
export let configProblem: string | null = problem;

/** Shared site: this bar. Its id is filled in by loadVenue() before the app renders. */
const venue: SharedVenue | null = SHARED && VENUE_SLUG ? { id: '', slug: VENUE_SLUG } : null;

function makeBackend(): Backend {
  if (!config) return new DemoBackend();
  try {
    if (SHARED) return new SupabaseBackend(config.url, config.key, { venue });
    return new SupabaseBackend(config.url, config.key, { schema: supabaseSchema(import.meta.env.VITE_SUPABASE_SCHEMA) });
  } catch (e) {
    configProblem = `Could not connect to Supabase: ${(e as Error).message}`;
    return new DemoBackend();
  }
}

/** Production when Supabase is configured; otherwise a self-contained demo. */
export const backend: Backend = makeBackend();

export const isDemo = backend.mode === 'demo' && !configProblem;
export const demoBackend = backend instanceof DemoBackend && !configProblem ? backend : null;

export interface VenueRow {
  id: string;
  slug: string;
  name: string;
  storage_prefix: string;
  branding: unknown;
}

/** Shared site: reads the racsy.venues table with the public key (no database client needed). */
async function venuesQuery(query: string): Promise<VenueRow[]> {
  if (!config) throw new Error('VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY are needed for the shared site.');
  let res: Response;
  try {
    res = await fetch(`${config.url}/rest/v1/venues?select=id,slug,name,storage_prefix,branding&active=eq.true&${query}`, {
      headers: { apikey: config.key, 'Accept-Profile': 'racsy' },
    });
  } catch {
    throw new Error('No connection. Check the Wi-Fi and reload the page.');
  }
  if (!res.ok) throw new Error(`Could not load the bar list (error ${res.status}). Reload the page to try again.`);
  return (await res.json()) as VenueRow[];
}

/** Shared site: every active bar, for the page at the site's root. */
export function listVenues() {
  return venuesQuery('order=sort');
}

/**
 * Shared site: looks up the bar named in the address and applies its branding.
 * Returns false when no active bar has that name.
 */
export async function loadVenue(): Promise<boolean> {
  if (!venue) return true;
  const [row] = await venuesQuery(`slug=eq.${encodeURIComponent(venue.slug)}`);
  if (!row) return false;
  venue.id = row.id;
  applyBranding(row.branding, { slug: row.slug, name: row.name, storagePrefix: row.storage_prefix });
  return true;
}

export * from './backend';
