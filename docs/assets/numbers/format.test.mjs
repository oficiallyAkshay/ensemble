import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { short } from './format.mjs';

test('short numbers use k and m', () => {
  assert.equal(short(860), '860');
  assert.equal(short(1240), '1.2k');
  assert.equal(short(5310), '5.3k');
  assert.equal(short(12000), '12k');
  assert.equal(short(999999), '999.9k');
  assert.equal(short(1450000), '1.4m');
  assert.equal(short(2000000000), '2b');
});

test('an unread number is not enough data, never 0', () => {
  assert.equal(short(null), 'not enough data yet');
  assert.equal(short(undefined), 'not enough data yet');
  assert.equal(short(NaN), 'not enough data yet');
  assert.equal(short(0), '0');
});

import { totals } from './format.mjs';

const FILE = {
  version: '1.0', product: 'ensemble', status: 'ok', window_days: 30, installs_sending: 128, active_installs: 83,
  usage: { daily_reports: 2410, messages_sent: 15300, minutes_talked: 9120, active_minutes: 38459 },
  adoption: { installs_reporting: 128, unique_users: 212 }, impact: {},
};

test('a file in the documented shape gives each number on the page', () => {
  assert.deepEqual(totals(FILE), { installs: 128, users: 212, sends: 15300, hours: 640, minutes: 9120, sessions: null });
  assert.equal(totals({ ...FILE, usage: { ...FILE.usage, sessions: 77 } }).sessions, 77);
});

test('a "no data yet" file leaves every number unread', () => {
  for (const v of Object.values(totals({ version: '1.0', product: 'ensemble', status: 'no data yet' }))) assert.equal(v, null);
});

test('totals leaves an unread number null, never 0', () => {
  const t = totals({ status: 'ok', installs_sending: '12', adoption: { unique_users: -1 }, usage: { messages_sent: 1.5, active_minutes: null } });
  for (const k of ['installs', 'users', 'sends', 'hours', 'minutes', 'sessions']) assert.equal(t[k], null);
  assert.equal(totals(null).installs, null);
  assert.equal(totals([]).installs, null);
  assert.equal(totals({ status: 'ok', usage: { messages_sent: 0 } }).sends, 0);
});

import { paintReach } from './format.mjs';

test('a 0 for installs or users is unread: nobody is counted yet', () => {
  const t = totals({ ...FILE, installs_sending: 0, adoption: { unique_users: 0 } });
  assert.equal(t.installs, null);
  assert.equal(t.users, null);
  assert.equal(totals({ ...FILE, usage: { messages_sent: 0 } }).sends, 0);
});

test('an unread install or user count hides its number with its label, and an empty row hides whole', () => {
  const span = (n) => ({ hidden: false, querySelector: () => ({ dataset: { n } }) });
  const spans = [span('installs'), span('users')];
  const row = { hidden: false, querySelectorAll: () => spans };
  const hidden = (raw) => { paintReach(row, raw); return [row.hidden, ...spans.map((s) => s.hidden)]; };
  assert.deepEqual(hidden({ installs: null, users: 3 }), [false, true, false]);
  assert.deepEqual(hidden({ installs: 2, users: null }), [false, false, true]);
  assert.deepEqual(hidden({ installs: 2, users: 3 }), [false, false, false]);
  assert.deepEqual(hidden({}), [true, true, true]);
});

test('the page loads the block from docs/assets, the folder the site publish copies', () => {
  const page = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
  const files = [...page.matchAll(/(?:src|href)="([^"]*numbers\/[^"]+)"/g)].map((m) => m[1]);
  assert.equal(files.length, 2);
  for (const f of files) assert.ok(f.startsWith('assets/') && existsSync(new URL('../../' + f, import.meta.url)), f);
});

test('an unread number keeps its small size on a phone, where the main window sets a very large one', () => {
  const css = readFileSync(new URL('./numbers.css', import.meta.url), 'utf8');
  assert.match(css, /^\.nx \.nx-v\.nodata \{ font: 500 15px/m);
});
