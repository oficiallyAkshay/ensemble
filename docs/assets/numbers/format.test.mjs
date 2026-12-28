import test from 'node:test';
import assert from 'node:assert/strict';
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
