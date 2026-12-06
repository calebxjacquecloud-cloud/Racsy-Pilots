/** Prints supabase/venue_schema.sql filled in for one venue:  npm run venue-sql -- <id> */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { supabaseSchema } from '../src/data/config';

const raw = process.argv[2];
const id = supabaseSchema(raw);
if (!raw || id === 'public') {
  console.error('Usage: npm run venue-sql -- <venue id>   (lowercase letters, numbers and _, not "public")');
  process.exit(1);
}
const sql = readFileSync(resolve(import.meta.dirname, '../supabase/venue_schema.sql'), 'utf8');
process.stdout.write(sql.replace(/__VENUE__/g, id));
