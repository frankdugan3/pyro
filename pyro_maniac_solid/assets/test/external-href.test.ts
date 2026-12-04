import { describe, expect, it } from 'vitest';
import { externalHref } from '../src/context';

// A navigation item or `go()` with a URL of another origin leaves the app: the
// Solid router takes only the app's own paths ("is not a routable path").
describe('externalHref', () => {
  it('is true for another origin and other schemes', () => {
    expect(externalHref('https://github.com/frankdugan3/pyro_maniac')).toBe(true);
    expect(externalHref('//example.com/docs')).toBe(true);
    expect(externalHref('mailto:brewer@example.com')).toBe(true);
  });

  it('is false for the app own paths and URLs', () => {
    expect(externalHref('/batches')).toBe(false);
    expect(externalHref('/batches?f[stage]=planned')).toBe(false);
    expect(externalHref('recipes')).toBe(false);
    expect(externalHref(`${window.location.origin}/today`)).toBe(false);
  });
});
