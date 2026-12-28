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
// A 0 for installs or users means nobody is counted yet, so those two are unread at 0 too.
export function totals(json) {
  const src = json && typeof json === 'object' && json.status === 'ok' ? json : {};
  const count = (v) => (Number.isInteger(v) && v >= 0 ? v : null);
  const people = (v) => count(v) || null;
  const usage = src.usage || {};
  const active = count(usage.active_minutes);
  return {
    installs: people(src.installs_sending),
    users: people((src.adoption || {}).unique_users),
    sends: count(usage.messages_sent),
    hours: active === null ? null : Math.floor(active / 60),
    minutes: count(usage.minutes_talked),
    sessions: count(usage.sessions),
  };
}

// The reach line under the numbers: an unread count goes with its label, and with none read the line goes too.
export function paintReach(row, raw) {
  const spans = [...row.querySelectorAll('span')];
  for (const s of spans) s.hidden = typeof raw[s.querySelector('[data-n]').dataset.n] !== 'number';
  row.hidden = spans.every((s) => s.hidden);
}
