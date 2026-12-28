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
