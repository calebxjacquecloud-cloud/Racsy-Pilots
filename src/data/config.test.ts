import { describe, expect, it } from 'vitest';
import { avatarBucket, readSupabaseConfig, supabaseSchema } from './config';

const KEY = 'sb_publishable_abc';

describe('readSupabaseConfig', () => {
  it('is demo mode when nothing is set', () => {
    expect(readSupabaseConfig(undefined, undefined)).toEqual({ config: null, problem: null });
  });
  it('accepts a normal project URL', () => {
    expect(readSupabaseConfig('https://abcd.supabase.co', KEY).config).toEqual({ url: 'https://abcd.supabase.co', key: KEY });
  });
  it('tidies copy-paste slips', () => {
    expect(readSupabaseConfig(' "https://abcd.supabase.co/rest/v1/" ', ` '${KEY}' `).config).toEqual({ url: 'https://abcd.supabase.co', key: KEY });
  });
  it('accepts a bare project ID', () => {
    expect(readSupabaseConfig('agxpviwscnmjvuovncpw', KEY).config?.url).toBe('https://agxpviwscnmjvuovncpw.supabase.co');
  });
  it('explains common mistakes', () => {
    expect(readSupabaseConfig('abcd.supabase.co', KEY).problem).toMatch(/not a web address/);
    expect(readSupabaseConfig('http://abcd.supabase.co', KEY).problem).toMatch(/https/);
    expect(readSupabaseConfig('https://supabase.com/dashboard/project/abcd', KEY).problem).toMatch(/dashboard/);
    expect(readSupabaseConfig('https://abcd.supabase.co', '').problem).toMatch(/ANON_KEY is missing/);
    expect(readSupabaseConfig('', KEY).problem).toMatch(/URL is missing/);
    expect(readSupabaseConfig('https://abcd.supabase.co', 'sb_secret_xyz').problem).toMatch(/SECRET/);
  });
});

describe('supabaseSchema', () => {
  it('defaults to public', () => {
    expect(supabaseSchema(undefined)).toBe('public');
    expect(supabaseSchema('  ')).toBe('public');
    expect(() => supabaseSchema('Robert"; drop')).toThrow(/VITE_SUPABASE_SCHEMA/);
  });
  it('uses a valid schema name and its photo bucket', () => {
    expect(supabaseSchema(' buddies ')).toBe('buddies');
    expect(supabaseSchema('"Buddies"')).toBe('buddies');
    expect(avatarBucket('buddies')).toBe('buddies-avatars');
    expect(avatarBucket('public')).toBe('avatars');
  });
});
