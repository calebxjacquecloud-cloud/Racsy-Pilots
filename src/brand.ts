import { BRANDS, resolveBrandId, secondBracketTitle } from './brands';

/**
 * This site's bar. The website reads VITE_BRAND at build time; Netlify functions read it at run
 * time. Blank means Charlie's, which keeps the original site working without the setting.
 */
const env = (import.meta as { env?: Record<string, string | undefined> }).env;
const proc = (globalThis as { process?: { env?: Record<string, string | undefined> } }).process;
const raw = env?.VITE_BRAND ?? proc?.env?.VITE_BRAND;

/** A setup mistake in VITE_BRAND (the app shows it instead of running), or null. */
export let BRAND_PROBLEM: string | null = null;
let id = 'charlies';
try {
  id = resolveBrandId(raw);
} catch (e) {
  BRAND_PROBLEM = (e as Error).message;
}
export const BRAND = BRANDS[id];

/** "Registration 6:30pm · Tournament 7:00pm" */
export const TIMES = `${BRAND.registrationLabel} ${BRAND.registration} · Tournament ${BRAND.start}`;

/** "Losers Bracket" / "Redemption Bracket" */
export const SECOND_BRACKET = secondBracketTitle(BRAND);
