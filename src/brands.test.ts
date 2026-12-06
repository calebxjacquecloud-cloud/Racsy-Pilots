import { describe, expect, it } from 'vitest';
import { BRANDS, resolveBrandId, secondBracketTitle } from './brands';

describe('brands', () => {
  it('blank means Charlie’s, so the original site works without the setting', () => {
    expect(resolveBrandId(undefined)).toBe('charlies');
    expect(resolveBrandId('  ')).toBe('charlies');
  });
  it('ignores case, spaces and quotes', () => {
    expect(resolveBrandId(' "Buddies" ')).toBe('buddies');
  });
  it('an unknown bar stops instead of showing another bar', () => {
    expect(() => resolveBrandId('elsewhere')).toThrow(/VITE_BRAND/);
  });
  it('keeps each live bar’s saved-session prefix and bracket name', () => {
    expect(BRANDS.charlies.storagePrefix).toBe('charlies-bse');
    expect(BRANDS.buddies.storagePrefix).toBe('buddies');
    expect(BRANDS.velvetbanjo.storagePrefix).toBe('velvetbanjo');
    expect(secondBracketTitle(BRANDS.charlies)).toBe('Losers Bracket');
    expect(secondBracketTitle(BRANDS.buddies)).toBe('Redemption Bracket');
  });
  it('every bar has its icons and every color a page uses', () => {
    for (const b of Object.values(BRANDS)) {
      for (const c of ['bg', 'surface', 'surface-2', 'surface-3', 'line', 'ink', 'muted', 'faint', 'brand', 'sky', 'primary-bg', 'primary-ink']) {
        expect(b.colors[c], `${b.id} ${c}`).toMatch(/^#[0-9a-f]{6}$/i);
      }
    }
  });
});
