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
