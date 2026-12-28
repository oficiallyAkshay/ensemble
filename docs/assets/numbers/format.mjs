// Short forms for the website numbers: 1.2k, 3.4m. Rounds down so a figure never reads higher than it is.
export const NO_DATA = 'not enough data yet';

export function short(n) {
  if (typeof n !== 'number' || !Number.isFinite(n) || n < 0) return NO_DATA;
  const units = [[1e9, 'b'], [1e6, 'm'], [1e3, 'k']];
  for (const [size, suffix] of units) {
    if (n >= size) {
      const v = Math.floor((n / size) * 10) / 10;
      return (Number.isInteger(v) ? String(v) : v.toFixed(1)) + suffix;
    }
  }
  return String(Math.floor(n));
}

export const KEYS = ['installs', 'users', 'sends', 'hours', 'minutes', 'sessions'];

// Reads the totals out of products/ensemble.json. Anything that is not a whole total of zero or more stays unread (null),
// so the page says "not enough data yet" and never shows 0 for a number nobody measured.
export function totals(json) {
  const src = json && typeof json === 'object' ? (json.totals && typeof json.totals === 'object' ? json.totals : json) : {};
  const out = {};
  for (const k of KEYS) out[k] = typeof src[k] === 'number' && Number.isFinite(src[k]) && src[k] >= 0 ? src[k] : null;
  return out;
}
