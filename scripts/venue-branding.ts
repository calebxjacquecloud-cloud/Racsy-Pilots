/**
 * Prints SQL that copies each bar's brand profile from src/brands.ts into
 * racsy.venues.branding, so the shared server and the one web site can read
 * a bar's look and wording at runtime instead of at build time.
 *
 *   npm run venue-branding            (all bars)
 *   npm run venue-branding velvetbanjo
 *
 * Paste the output into the Supabase SQL editor. It only updates venues that
 * already exist, and running it twice changes nothing.
 */
import { BRANDS } from '../src/brands';

const only = process.argv.slice(2);
const ids = Object.keys(BRANDS).filter((id) => !only.length || only.includes(id));
const unknown = only.filter((id) => !(id in BRANDS));
if (unknown.length) {
  console.error(`Unknown bar: ${unknown.join(', ')}. Use one of: ${Object.keys(BRANDS).join(', ')}.`);
  process.exit(1);
}

const quote = (s: string) => `'${s.replace(/'/g, "''")}'`;

console.log('-- Racsy: venue branding from src/brands.ts');
for (const id of ids) {
  const brand = BRANDS[id as keyof typeof BRANDS];
  console.log(
    `update racsy.venues set branding = ${quote(JSON.stringify(brand))}::jsonb where slug = ${quote(id)};`,
  );
}
